# Golden model versus PyTorch float32 on a Vietnamese retrieval example, 2026-12-15

Source of table `tab:accuracy` of the report (22 sentences: one query and 21 passages). The same
comparison had been run before with `model/main.py`, whose output `model/report.md` is not
tracked in git (`model/.gitignore`). This run repeats it so that the numbers have a raw output in
the repository; its `report.md` is byte-identical to the earlier local file (md5
`6f996f731770ef1f94ca71e80c6fe60f` for both).

## Setup

- **Machine:** laptop, Intel Core i7-10750H, Windows 11 Pro (build 26300), Git Bash.
- **Commit:** `77a0110` (branch `dev`); `model/golden/` unchanged since `0f854b1`;
  `model/main.py` md5 `2df68816046ee4dc3a745923d5f3baf4`.
- **Environment** `model/.venv`: Python 3.12.10, PyTorch 2.15.0+cpu, transformers 5.22.0,
  NumPy 2.5.4. Hugging Face offline mode (`HF_HUB_OFFLINE=1`): the tokenizer came from the local
  cache, nothing was downloaded.
- **Weights:** `pretrained/paraphrase-multilingual-MiniLM-L12-v2/` (unmodified Hugging Face
  download), the same weights for the golden model and for PyTorch.
- The result is deterministic (integer golden model, float32 PyTorch on the CPU); a Vivado xsim
  regression ran on the same machine at the same time, which does not affect it.

## Command

From the repo root, in Git Bash:

```bash
printf 'chó là động vật như thế nào?\n\n' | HF_HUB_OFFLINE=1 PYTHONUTF8=1 \
    model/.venv/Scripts/python.exe model/main.py > run.log 2>&1
cp model/report.md results/2026-12-15-accuracy-rag-example/report.md
```

The query is typed on the first prompt; the empty line selects the 21 default passages of
`model/main.py`.

## Files

| File | Content |
| --- | --- |
| `report.md` | Output of `model/main.py` (Vietnamese): ranking by both models, score errors, cosine of every embedding, error per layer and per block for the query |
| `run.log` | Console output (local path replaced by `<repo>`) |

## Main results

- Cosine of the embeddings, golden model vs float32: minimum 0.998461, mean 0.99923 over 22
  sentences.
- Retrieval score (query–passage cosine): mean absolute error 0.00456, maximum 0.01058.
- Ranking: the same best passage and the same first 11 ranks; two swaps among unrelated passages
  further down.
- Per layer (query, 10 tokens): cosine with float32 above 0.999 after every encoder layer
  (lowest 0.999056 after layer 11), 0.999493 after pooling.
