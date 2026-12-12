from pathlib import Path

MODEL_ID = "onnx-community/paraphrase-multilingual-MiniLM-L12-v2-ONNX"
# Pre-trained model downloaded from Hugging Face (MODEL_ID), kept unmodified and untracked in
# pretrained/ at the repository root. FP32 graph for the golden model and the float baseline;
# INT8 graph (ONNX Runtime, AVX2) for the laptop baseline.
REPO_ROOT = Path(__file__).resolve().parents[2]
PRETRAINED_DIR = REPO_ROOT / "pretrained" / "paraphrase-multilingual-MiniLM-L12-v2"
MODEL_PATH = PRETRAINED_DIR / "onnx" / "model.onnx"
MODEL_INT8_PATH = PRETRAINED_DIR / "onnx" / "model_quint8_avx2.onnx"
DEFAULT_TEXT = "AXI hỗ trợ nhiều giao dịch outstanding như thế nào?"

HIDDEN_SIZE = 384
NUM_HEADS = 12
HEAD_DIM = HIDDEN_SIZE // NUM_HEADS  # 384 / 12 = 32
INTERMEDIATE_SIZE = 1536
NUM_LAYERS = 12
VOCAB_SIZE = 250037
MAX_POSITION = 512
TYPE_VOCAB_SIZE = 2
LAYER_NORM_EPS = 1e-12
