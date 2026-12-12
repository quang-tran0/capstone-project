from __future__ import annotations

import math
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from .config import QuantConfig
from .fixed_point import IntegerGELU, IntegerSoftmax, add_residual, integer_layer_norm
from .model_loader import SafeTensorWeights, load_model_config
from .quantization import (
    QuantizedTensor,
    fixed_multiplier,
    integer_matmul,
    quantize,
    requantize_with_multiplier,
    rounded_shift,
    rounded_divide,
    saturate,
)


def _dtype(bits: int):
    return np.int8 if bits <= 8 else np.int16 if bits <= 16 else np.int32


class QuantLinear:
    def __init__(
        self,
        weights: SafeTensorWeights,
        prefix: str,
        input_scale: float,
        output_scale: float,
        config: QuantConfig,
    ):
        weight = weights.numpy(prefix + ".weight")
        qweight = quantize(weight, bits=config.weight_bits, axis=0)
        self.weight = qweight.values
        self.weight_scale = np.asarray(qweight.scale, dtype=np.float64)
        self.input_scale = input_scale
        self.output_scale = output_scale
        self.output_bits = config.activation_bits
        self.accumulator_bits = config.accumulator_bits
        bias = weights.numpy(prefix + ".bias")
        self.bias = np.rint(bias / (input_scale * self.weight_scale)).astype(np.int64)
        self.multiplier_q30 = fixed_multiplier(input_scale * self.weight_scale / output_scale)

    def __call__(self, tensor: QuantizedTensor) -> QuantizedTensor:
        if not math.isclose(float(tensor.scale), self.input_scale, rel_tol=1e-8):
            raise ValueError(f"linear input scale mismatch: {tensor.scale} != {self.input_scale}")
        acc = integer_matmul(tensor.values, self.weight.T) + self.bias
        if self.accumulator_bits < 64:
            acc = saturate(acc, self.accumulator_bits)
        output = requantize_with_multiplier(acc, self.multiplier_q30, bits=self.output_bits)
        return QuantizedTensor(output, self.output_scale, bits=self.output_bits)


@dataclass
class LayerFormats:
    hidden_in: float
    q: float
    k: float
    v: float
    score: float
    attention_output: float
    attention_residual: float
    attention_norm: float
    ffn_intermediate: float
    gelu: float
    ffn_output: float
    ffn_residual: float
    layer_output: float


class QuantizedEncoderLayer:
    def __init__(self, index: int, weights: SafeTensorWeights, config: QuantConfig, hidden_in: float):
        self.index = index
        self.config = config
        base = f"encoder.layer.{index}"
        self.formats = LayerFormats(
            hidden_in,
            config.scale(f"layer.{index}.q", 16.0),
            config.scale(f"layer.{index}.k", 16.0),
            config.scale(f"layer.{index}.v", 16.0),
            config.scale(f"layer.{index}.attention_score", 32.0),
            config.scale(f"layer.{index}.attention_output", 16.0),
            config.scale(f"layer.{index}.attention_residual", 16.0),
            config.scale(f"layer.{index}.attention_layernorm", 8.0),
            config.scale(f"layer.{index}.ffn_intermediate", 32.0),
            config.scale(f"layer.{index}.gelu", 32.0),
            config.scale(f"layer.{index}.ffn_output", 16.0),
            config.scale(f"layer.{index}.ffn_residual", 64.0),
            config.scale(f"layer.{index}.layer_output", 8.0),
        )
        f = self.formats
        self.query = QuantLinear(weights, base + ".attention.self.query", f.hidden_in, f.q, config)
        self.key = QuantLinear(weights, base + ".attention.self.key", f.hidden_in, f.k, config)
        self.value = QuantLinear(weights, base + ".attention.self.value", f.hidden_in, f.v, config)
        self.attention_dense = QuantLinear(weights, base + ".attention.output.dense", f.v, f.attention_output, config)
        self.intermediate = QuantLinear(weights, base + ".intermediate.dense", f.attention_norm, f.ffn_intermediate, config)
        self.output = QuantLinear(weights, base + ".output.dense", f.gelu, f.ffn_output, config)
        self.softmax = IntegerSoftmax(f.score, config.probability_bits)
        self.gelu = IntegerGELU(f.ffn_intermediate, f.gelu, config.activation_bits)
        self.attn_gamma = np.rint(weights.numpy(base + ".attention.output.LayerNorm.weight") * (1 << 12)).astype(np.int16)
        self.attn_beta = weights.numpy(base + ".attention.output.LayerNorm.bias")
        self.out_gamma = np.rint(weights.numpy(base + ".output.LayerNorm.weight") * (1 << 12)).astype(np.int16)
        self.out_beta = weights.numpy(base + ".output.LayerNorm.bias")
        self.epsilon = 1e-12
        self.score_multiplier_q30 = int(fixed_multiplier(f.q * f.k / (math.sqrt(32.0) * f.score)))
        self.attention_residual_multipliers = (
            int(fixed_multiplier(f.hidden_in / f.attention_residual)),
            int(fixed_multiplier(f.attention_output / f.attention_residual)),
        )
        self.ffn_residual_multipliers = (
            int(fixed_multiplier(f.attention_norm / f.ffn_residual)),
            int(fixed_multiplier(f.ffn_output / f.ffn_residual)),
        )
        self.attn_epsilon_codes = int(round(self.epsilon * 384**3 / f.attention_residual**2))
        self.out_epsilon_codes = int(round(self.epsilon * 384**3 / f.ffn_residual**2))
        self.attn_affine_multiplier = int(fixed_multiplier(1.0 / ((1 << 27) * f.attention_norm)))
        self.out_affine_multiplier = int(fixed_multiplier(1.0 / ((1 << 27) * f.layer_output)))

    @staticmethod
    def _heads(tensor: QuantizedTensor) -> np.ndarray:
        batch, sequence, _ = tensor.values.shape
        return tensor.values.reshape(batch, sequence, 12, 32).transpose(0, 2, 1, 3)

    def forward(self, hidden: QuantizedTensor, attention_mask: np.ndarray, capture: dict[str, np.ndarray] | None) -> QuantizedTensor:
        prefix = f"layer.{self.index}"
        q, k, v = self.query(hidden), self.key(hidden), self.value(hidden)
        qh, kh, vh = self._heads(q), self._heads(k), self._heads(v)
        score_acc = integer_matmul(qh, kh.swapaxes(-1, -2))
        if self.config.accumulator_bits < 64:
            score_acc = saturate(score_acc, self.config.accumulator_bits)
        score_values = requantize_with_multiplier(score_acc, self.score_multiplier_q30, bits=self.config.activation_bits)
        scores = QuantizedTensor(score_values, self.formats.score, bits=self.config.activation_bits)
        key_mask = attention_mask[:, None, None, :].astype(bool)
        probabilities = self.softmax(scores, key_mask)
        context_acc = integer_matmul(probabilities.values, vh)
        if self.config.accumulator_bits < 64:
            context_acc = saturate(context_acc, self.config.accumulator_bits)
        context_values = rounded_divide(context_acc, (1 << self.config.probability_bits) - 1)
        context_values = saturate(context_values, self.config.activation_bits).astype(_dtype(self.config.activation_bits))
        batch, _, sequence, _ = context_values.shape
        context_values = context_values.transpose(0, 2, 1, 3).reshape(batch, sequence, 384)
        context = QuantizedTensor(context_values, self.formats.v, bits=self.config.activation_bits)
        attention_output = self.attention_dense(context)
        attention_residual = add_residual(
            hidden,
            attention_output,
            self.formats.attention_residual,
            self.config.activation_bits,
            self.attention_residual_multipliers,
        )
        attention_norm = integer_layer_norm(
            attention_residual,
            self.attn_gamma,
            self.attn_beta,
            self.formats.attention_norm,
            self.config.activation_bits,
            self.epsilon,
            epsilon_codes=self.attn_epsilon_codes,
            affine_multiplier_q30=self.attn_affine_multiplier,
        )
        intermediate = self.intermediate(attention_norm)
        gelu = self.gelu(intermediate)
        ffn_output = self.output(gelu)
        output_residual = add_residual(
            attention_norm,
            ffn_output,
            self.formats.ffn_residual,
            self.config.activation_bits,
            self.ffn_residual_multipliers,
        )
        layer_output = integer_layer_norm(
            output_residual,
            self.out_gamma,
            self.out_beta,
            self.formats.layer_output,
            self.config.activation_bits,
            self.epsilon,
            epsilon_codes=self.out_epsilon_codes,
            affine_multiplier_q30=self.out_affine_multiplier,
        )
        if capture is not None:
            tensors = {
                "q": q,
                "k": k,
                "v": v,
                "attention_score": scores,
                "attention_probability": probabilities,
                "attention_context": context,
                "attention_output": attention_output,
                "attention_layernorm": attention_norm,
                "ffn_intermediate": intermediate,
                "gelu": gelu,
                "ffn_output": ffn_output,
                "layer_output": layer_output,
            }
            capture.update({f"{prefix}.{name}": value.dequantize() for name, value in tensors.items()})
        return layer_output


class QuantizedMiniLM:
    """Explicit integer/fixed-point MiniLM encoder; Hugging Face is never called here."""

    def __init__(self, model_path: str | Path, config: QuantConfig | None = None):
        self.config = config or QuantConfig.preset("w8a16")
        model_config = load_model_config(model_path)
        weights = SafeTensorWeights(model_path)
        self.max_positions = model_config["max_position_embeddings"]
        self.epsilon = model_config["layer_norm_eps"]
        self.embedding_sum_scale = self.config.scale("embedding_sum", 8.0)
        self.embedding_output_scale = self.config.scale("embedding_output", 8.0)
        self.word_embeddings = quantize(weights.numpy("embeddings.word_embeddings.weight"), bits=8, axis=0)
        self.position_embeddings = quantize(weights.numpy("embeddings.position_embeddings.weight"), bits=8, axis=0)
        self.token_type_embeddings = quantize(weights.numpy("embeddings.token_type_embeddings.weight"), bits=8, axis=0)
        self.word_embedding_multipliers = fixed_multiplier(np.asarray(self.word_embeddings.scale) / self.embedding_sum_scale)
        self.position_embedding_multipliers = fixed_multiplier(np.asarray(self.position_embeddings.scale) / self.embedding_sum_scale)
        self.token_type_embedding_multipliers = fixed_multiplier(np.asarray(self.token_type_embeddings.scale) / self.embedding_sum_scale)
        self.embedding_gamma = np.rint(weights.numpy("embeddings.LayerNorm.weight") * (1 << 12)).astype(np.int16)
        self.embedding_beta = weights.numpy("embeddings.LayerNorm.bias")
        self.embedding_epsilon_codes = int(round(self.epsilon * 384**3 / self.embedding_sum_scale**2))
        self.embedding_affine_multiplier = int(fixed_multiplier(1.0 / ((1 << 27) * self.embedding_output_scale)))
        self.layers: list[QuantizedEncoderLayer] = []
        hidden_scale = self.embedding_output_scale
        for index in range(model_config["num_hidden_layers"]):
            layer = QuantizedEncoderLayer(index, weights, self.config, hidden_scale)
            self.layers.append(layer)
            hidden_scale = layer.formats.layer_output
        self.output_scale = hidden_scale

    def _embedding_lookup(self, table: QuantizedTensor, multipliers: np.ndarray, indices: np.ndarray) -> np.ndarray:
        values = table.values[indices]
        result = rounded_shift(values.astype(np.int64) * multipliers[indices][..., None], 30)
        return saturate(result, self.config.activation_bits).astype(_dtype(self.config.activation_bits))

    def embed(self, input_ids: np.ndarray, token_type_ids: np.ndarray) -> QuantizedTensor:
        batch, sequence = input_ids.shape
        if sequence > self.max_positions:
            raise ValueError(f"sequence length {sequence} exceeds {self.max_positions}")
        position_ids = np.broadcast_to(np.arange(sequence), (batch, sequence))
        summed = (
            self._embedding_lookup(self.word_embeddings, self.word_embedding_multipliers, input_ids).astype(np.int64)
            + self._embedding_lookup(self.position_embeddings, self.position_embedding_multipliers, position_ids).astype(np.int64)
            + self._embedding_lookup(self.token_type_embeddings, self.token_type_embedding_multipliers, token_type_ids).astype(np.int64)
        )
        summed = saturate(summed, self.config.activation_bits).astype(_dtype(self.config.activation_bits))
        tensor = QuantizedTensor(summed, self.embedding_sum_scale, bits=self.config.activation_bits)
        return integer_layer_norm(
            tensor,
            self.embedding_gamma,
            self.embedding_beta,
            self.embedding_output_scale,
            self.config.activation_bits,
            self.epsilon,
            epsilon_codes=self.embedding_epsilon_codes,
            affine_multiplier_q30=self.embedding_affine_multiplier,
        )

    def forward(
        self,
        input_ids,
        attention_mask,
        token_type_ids=None,
        capture: bool = False,
    ) -> tuple[QuantizedTensor, dict[str, np.ndarray]]:
        input_ids = np.asarray(input_ids, dtype=np.int64)
        attention_mask = np.asarray(attention_mask, dtype=np.int64)
        token_type_ids = np.zeros_like(input_ids) if token_type_ids is None else np.asarray(token_type_ids, dtype=np.int64)
        tensors: dict[str, np.ndarray] | None = {} if capture else None
        hidden = self.embed(input_ids, token_type_ids)
        if tensors is not None:
            tensors["embedding_output"] = hidden.dequantize()
        for layer in self.layers:
            hidden = layer.forward(hidden, attention_mask, tensors)
        mask = attention_mask[..., None].astype(np.int64)
        count = np.maximum(np.sum(mask, axis=1), 1)
        pooled = rounded_divide(np.sum(hidden.values.astype(np.int64) * mask, axis=1), count)
        pooled = saturate(pooled, self.config.activation_bits).astype(_dtype(self.config.activation_bits))
        sentence = QuantizedTensor(pooled, hidden.scale, bits=self.config.activation_bits)
        if tensors is not None:
            tensors["last_hidden_state"] = hidden.dequantize()
            tensors["sentence_embedding"] = sentence.dequantize()
        return sentence, tensors or {}
