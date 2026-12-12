import numpy as np
import pytest

from model.model_quant.config import QuantConfig, default_model_path
from model.model_quant.hf_reference import HFReference
from model.model_quant.model_loader import architecture_report
from model.model_quant.quantized_model import QuantizedMiniLM


MODEL_PATH = default_model_path()
pytestmark = pytest.mark.skipif(not (MODEL_PATH / "model.safetensors").exists(), reason="local model is unavailable")


@pytest.fixture(scope="module")
def prepared():
    reference = HFReference(MODEL_PATH)
    sentence = "Xin chào thế giới"
    hf_embedding, tokens, hf_tensors = reference.encode([sentence], capture=True)
    config = QuantConfig.preset("w8a16")
    config.ranges = {name: float(np.max(np.abs(value)) * 1.05) for name, value in hf_tensors.items()}
    config.ranges["embedding_sum"] = 8.0
    model = QuantizedMiniLM(MODEL_PATH, config)
    return reference, model, hf_embedding, tokens


@pytest.mark.functional
def test_architecture_configuration():
    report = architecture_report(MODEL_PATH)
    assert report == {
        "hidden_size": 384,
        "encoder_layers": 12,
        "attention_heads": 12,
        "head_dimension": 32,
        "intermediate_size": 1536,
        "sentence_embedding": 384,
        "vocab_size": 250037,
        "max_position_embeddings": 512,
        "activation_type": "gelu",
        "layer_norm_epsilon": 1e-12,
        "parameter_count": 117653760,
    }


@pytest.mark.functional
def test_quantized_embedding_and_one_layer(prepared):
    _, model, _, tokens = prepared
    hidden = model.embed(tokens["input_ids"].numpy(), tokens["token_type_ids"].numpy())
    assert hidden.values.dtype == np.int16 and hidden.values.shape == (1, 6, 384)
    output = model.layers[0].forward(hidden, tokens["attention_mask"].numpy(), None)
    assert output.values.dtype == np.int16 and output.values.shape == hidden.values.shape


@pytest.mark.functional
def test_full_model_shape_determinism_and_finiteness(prepared):
    _, model, _, tokens = prepared
    first, _ = model.forward(tokens["input_ids"], tokens["attention_mask"], tokens["token_type_ids"])
    second, _ = model.forward(tokens["input_ids"], tokens["attention_mask"], tokens["token_type_ids"])
    assert first.values.shape == (1, 384)
    np.testing.assert_array_equal(first.values, second.values)
    assert np.isfinite(first.dequantize()).all()


@pytest.mark.functional
def test_padding_mask_behavior(prepared):
    reference, model, _, _ = prepared
    batch = reference.tokenize(["Xin chào thế giới", "This is a longer sentence used to create padding."])
    single = reference.tokenize(["Xin chào thế giới"])
    batch_output, _ = model.forward(batch["input_ids"], batch["attention_mask"], batch["token_type_ids"])
    single_output, _ = model.forward(single["input_ids"], single["attention_mask"], single["token_type_ids"])
    np.testing.assert_array_equal(batch_output.values[0], single_output.values[0])


@pytest.mark.accuracy
def test_final_quantized_vs_hf(prepared):
    _, model, hf_embedding, tokens = prepared
    output, _ = model.forward(tokens["input_ids"], tokens["attention_mask"], tokens["token_type_ids"])
    quantized = output.dequantize()
    cosine = float(np.sum(hf_embedding * quantized) / (np.linalg.norm(hf_embedding) * np.linalg.norm(quantized)))
    assert cosine > 0.99
    assert np.sqrt(np.mean((hf_embedding - quantized) ** 2)) < 0.01
