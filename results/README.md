# Measurement results

Raw output of measurement runs: board, host CPU and host GPU. Each run has its own folder,
named `<date>-<topic>`, with a README that gives the machine, the git commit, the build and the
exact commands. Files are kept as the tools wrote them (local paths and user names removed).

Numbers that may go into the paper are logged in
[`docs/research/data-log.md`](../docs/research/data-log.md), whose entries point here. The
report takes its numbers from these files.

| Folder | Machine | What |
| --- | --- | --- |
| [`2026-12-12-kv260-board/`](2026-12-12-kv260-board/) | KV260 over JTAG (host: i7-10750H laptop) | Sentence latency vs length (PS+PL and ARM only), repeatability, SYSMON, synthetic GEMM sweeps, RAG bit-exactness, Vivado power estimate |
| [`2026-12-13-host-cpu-gpu/`](2026-12-13-host-cpu-gpu/) | i7-10750H laptop, GTX 1650 Ti | Baselines: PyTorch FP32/INT8 and ONNX Runtime INT8 on the CPU; PyTorch FP32/FP16 and ONNX Runtime CUDA on the GPU, with GPU power |
| [`2026-12-14-regression-xsim/`](2026-12-14-regression-xsim/) | i7-10750H laptop, Vivado xsim 2025.1 | Block regression, first xsim run: 97/149 (testbench problems; superseded) |
| [`2026-12-15-regression-xsim/`](2026-12-15-regression-xsim/) | i7-10750H laptop, Vivado xsim 2025.1 | Block regression after the testbench fixes: 149/149 |
| [`2026-12-15-accuracy-rag-example/`](2026-12-15-accuracy-rag-example/) | i7-10750H laptop | Golden model vs float32 on the 22-sentence retrieval example (D016) |
| [`2026-12-15-coverage-xsim/`](2026-12-15-coverage-xsim/) | i7-10750H laptop, Vivado xsim 2025.1 | Code coverage of the block regression (D017): statements 99.5 %, branches 99.1 %, conditions 97.5 % |

Earlier board results from the first bring-up are in [`sw/results/`](../sw/results/)
(`bench.py`, `rag_demo.py` and the host tests write there by default).

The scripts are in `sw/host/`: `bench.py`, `rag_demo.py`, `check_model.py`, `sweep.py` (all the
sweeps; `python sw/host/sweep.py <stage> <output folder>`) and `plot_results.py` (the charts of
the report).
