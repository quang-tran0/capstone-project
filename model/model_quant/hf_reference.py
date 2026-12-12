from __future__ import annotations

if __package__ in (None, ""):
    import sys
    from pathlib import Path

    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import argparse
import json
import math
from pathlib import Path

import numpy as np
import torch
from transformers import AutoModel, AutoTokenizer

from model.model_quant.config import TEST_SENTENCES, default_model_path
from model.model_quant.model_loader import architecture_report


def masked_mean_pool(last_hidden_state: torch.Tensor, attention_mask: torch.Tensor) -> torch.Tensor:
    mask = attention_mask.unsqueeze(-1).to(last_hidden_state.dtype)
    return (last_hidden_state * mask).sum(dim=1) / mask.sum(dim=1).clamp_min(1)


class HFReference:
    def __init__(self, model_path: str | Path):
        self.model_path = Path(model_path)
        architecture_report(self.model_path)
        self.tokenizer = AutoTokenizer.from_pretrained(self.model_path, local_files_only=True)
        self.model = AutoModel.from_pretrained(
            self.model_path, local_files_only=True, attn_implementation="eager"
        ).eval()

    def tokenize(self, sentences: str | list[str]) -> dict[str, torch.Tensor]:
        return self.tokenizer(sentences, padding=True, truncation=True, return_tensors="pt")

    def run_tokens(self, tokens: dict[str, torch.Tensor], capture: bool = False) -> tuple[np.ndarray, dict[str, np.ndarray]]:
        captured: dict[str, np.ndarray] = {}
        handles = []

        def hook(name: str, select=lambda output: output):
            def save(_module, _inputs, output):
                value = select(output)
                captured[name] = value.detach().cpu().float().numpy()
            return save

        def pre_hook(name: str):
            def save(_module, inputs):
                captured[name] = inputs[0].detach().cpu().float().numpy()
            return save

        if capture:
            handles.append(self.model.embeddings.register_forward_hook(hook("embedding_output")))
            for i, layer in enumerate(self.model.encoder.layer):
                prefix = f"layer.{i}"
                handles.extend(
                    [
                        layer.attention.self.query.register_forward_hook(hook(f"{prefix}.q")),
                        layer.attention.self.key.register_forward_hook(hook(f"{prefix}.k")),
                        layer.attention.self.value.register_forward_hook(hook(f"{prefix}.v")),
                        layer.attention.self.register_forward_hook(hook(f"{prefix}.attention_context", lambda x: x[0])),
                        layer.attention.output.dense.register_forward_hook(hook(f"{prefix}.attention_output")),
                        layer.attention.output.LayerNorm.register_forward_pre_hook(pre_hook(f"{prefix}.attention_residual")),
                        layer.attention.output.LayerNorm.register_forward_hook(hook(f"{prefix}.attention_layernorm")),
                        layer.intermediate.dense.register_forward_hook(hook(f"{prefix}.ffn_intermediate")),
                        layer.intermediate.register_forward_hook(hook(f"{prefix}.gelu")),
                        layer.output.dense.register_forward_hook(hook(f"{prefix}.ffn_output")),
                        layer.output.LayerNorm.register_forward_pre_hook(pre_hook(f"{prefix}.ffn_residual")),
                        layer.output.register_forward_hook(hook(f"{prefix}.layer_output")),
                    ]
                )
        with torch.no_grad():
            output = self.model(**tokens, output_hidden_states=True, output_attentions=capture, return_dict=True)
            sentence = masked_mean_pool(output.last_hidden_state, tokens["attention_mask"])
        if capture:
            for i, attention in enumerate(output.attentions):
                captured[f"layer.{i}.attention_probability"] = attention.detach().cpu().float().numpy()
                q = captured[f"layer.{i}.q"].reshape(attention.shape[0], -1, 12, 32).transpose(0, 2, 1, 3)
                k = captured[f"layer.{i}.k"].reshape(attention.shape[0], -1, 12, 32).transpose(0, 2, 1, 3)
                captured[f"layer.{i}.attention_score"] = q @ k.transpose(0, 1, 3, 2) / math.sqrt(32)
            captured["last_hidden_state"] = output.last_hidden_state.detach().cpu().float().numpy()
            captured["sentence_embedding"] = sentence.detach().cpu().float().numpy()
            for handle in handles:
                handle.remove()
        return sentence.detach().cpu().float().numpy(), captured

    def encode(self, sentences: str | list[str], capture: bool = False):
        tokens = self.tokenize(sentences)
        embedding, tensors = self.run_tokens(tokens, capture)
        return embedding, tokens, tensors


def main() -> None:
    parser = argparse.ArgumentParser(description="Offline Hugging Face FP32 reference")
    parser.add_argument("--model-path", type=Path, default=default_model_path())
    parser.add_argument("--sentence", action="append")
    args = parser.parse_args()
    reference = HFReference(args.model_path)
    sentences = args.sentence or TEST_SENTENCES[:2]
    embeddings, tokens, _ = reference.encode(sentences)
    print(json.dumps(architecture_report(args.model_path), indent=2))
    print(f"input shape: {tuple(tokens['input_ids'].shape)}")
    print(f"sentence embedding shape: {embeddings.shape}")
    print(f"finite: {np.isfinite(embeddings).all()}")


if __name__ == "__main__":
    main()
