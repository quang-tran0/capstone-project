---
tags: [research, related-work]
---

# Survey of related work

Survey date: **2026-11-27**. Every conclusion below holds only within the sources and search
terms covered; in the report, write "according to the team's survey of OpenAlex up to
2026-11-27".

> **Warning (2026-12-12):** `docs/report/guidelines/01-integrity.md` records that three works
> listed here were removed from the report because they could not be verified: the IoT-J 2026
> paper on the KV260 (vector-level pipelined attention), the BETO thesis (U. Distrital) and
> QFlash. They are marked ⚠ below. Do not cite them, or count them for or against a gap, until
> their source has been found and opened.

## 1. Method

| Step | Details | Papers |
|---|---|---|
| Source | [OpenAlex](https://openalex.org) (metadata + abstract index of IEEE, ACM, Elsevier, MDPI, arXiv, theses). Semantic Scholar was rate-limited (HTTP 429), so it was not used | |
| Keyword search | 29 queries, year ≥ 2019, first 200 results of each query (list in [`scripts/collect.py`](scripts/collect.py)) | |
| Snowballing | Papers **citing** 8 seed papers: I-BERT, FQ-BERT, FTRANS, A3, SpAtten, Auto-ViT-Acc, the 2025 KV260 paper, Sentence-BERT (for Sentence-BERT, only papers mentioning FPGA/accelerator/hardware) | |
| Total collected | After removing duplicates | 3 832 |
| Automatic screening | Title + abstract must contain (FPGA or Xilinx/Zynq/KV260/…) **and** (transformer/BERT/attention/LLM/encoder) ([`scripts/screen.py`](scripts/screen.py)) | 727 |
| Read by hand | Abstracts of the papers tagged BERT-family (69) and embedding/retrieval (19) | ~90 |

The 727 papers with their tags: [screened-papers.csv](screened-papers.csv).

To rerun:

```bash
python -I docs/research/scripts/collect.py temp/slr
python -I docs/research/scripts/supplement.py temp/slr
python -I docs/research/scripts/screen.py temp/slr
```

**Limits:**

- Only **abstracts** were read; detailed numbers (latency, resources, MHz) must be checked in the
  full text.
- For seed papers with many citations (I-BERT 526, FTRANS 278, A3, SpAtten), the second page of
  the citer list failed in the API; this was compensated with a "citer + the word FPGA" query, so
  citers that do not mention FPGA may be missing.
- The NPE paper (FPGA overlay for NLP, 2021) could not be found by title in OpenAlex; it is known
  through a survey.
- Keyword screening: a paper without the word "FPGA" in its abstract is dropped.

## 2. Main results

### 2.1. Sentence embedding / Sentence-BERT-style models on FPGA: **none found**

Among the 727 FPGA + Transformer papers, **none** accelerates a sentence-embedding model
(Sentence-BERT, MiniLM, multilingual models) to produce vectors for retrieval. Extra web
searches found none either. Closest:

| Paper | Content | Difference from the project |
|---|---|---|
| [BERT paraphrase detection, *Array* 2026](https://doi.org/10.1016/j.array.2026.101288) | INT8 BERT for sentence-pair classification (MRPC), on CPU + Intel Agilex 7 through FPGA AI Suite | Sentence-pair classification (cross-encoder), datacenter FPGA, existing toolchain, no hand-written RTL |
| [DIRC-RAG, arXiv 2510.25278](https://arxiv.org/pdf/2510.25278) | Edge RAG with all-MiniLM-L6-v2 | Hardware is ReRAM in-memory computing, not an FPGA |
| [Wearable RAG retrieval, arXiv 2510.27107](https://arxiv.org/pdf/2510.27107) | Retrieval accelerator for a wearable medical device, MiniLM-L6 | Post-layout ASIC simulation |

### 2.2. BERT / Transformer encoders on the **KV260 or Zynq UltraScale+** (direct competitors)

| Paper | Board | Scope on the PL | Approach | Notes |
|---|---|---|---|---|
| [Li & Chen, arXiv 2503.16731 (2025)](https://arxiv.org/html/2503.16731v1) | **KV260** | Only the QKV projection of DistilBERT | HLS, 100 MHz, PYNQ | ~7× over ARM PyTorch for the matmul, little end-to-end gain |
| ⚠ [GEMM for BETO/BERT on the KV260 (thesis, U. Distrital, 2026)](https://openalex.org/W7214144193) | **KV260** | GEMM of the Q, K, V projections of BETO (Spanish BERT) | Vitis HLS → Vivado | Very close to the project in board and scope; monolingual model, no embeddings |
| ⚠ [Vector-level pipelined attention, IEEE IoT-J 2026](https://doi.org/10.1109/jiot.2026.3748879) | **KV260** | Scaled dot-product attention, online softmax | Integrated with ViT-tiny, DistilBERT | Accelerates attention, not the whole layer |
| [FQ-BERT, DATE 2021](https://arxiv.org/pdf/2103.02800) | ZCU102 / ZCU111 | Whole encoder, with softmax and LayerNorm cores | 4-bit weights, 8-bit activations, weights over AXI4 from DDR | 3.18 fps/W; SST-2/MNLI classification |
| [FQ MA-BERT, IEEE Access 2025](https://doi.org/10.1109/access.2025.3581957) | Zynq UltraScale+ | Whole model, no non-linear circuits (replaced by matrix operations) | INT8 activations, ternary weights | 1.8× resource efficiency over earlier FPGA work |
| ⚠ [QFlash, IEEE TC 2026](https://doi.org/10.1109/tc.2026.3740849) | Alveo U50, ZCU102 | Full-integer encoder, fused attention, online softmax | ViT and BERT, long sequences | |
| [ELBERT, ISVLSI 2022](https://doi.org/10.1109/isvlsi54635.2022.00092) | FPGA (details in the full text) | ALBERT + early exit, weights on chip | Parameter sharing to fit on chip | 1.29 fps/W |

### 2.3. Integer-only Transformers on FPGA (same philosophy as the team's golden model)

| Paper | Main idea |
|---|---|
| [I-BERT, ICML 2021](https://arxiv.org/pdf/2101.01321) | Foundation: integer approximations of GELU, softmax, LayerNorm. An algorithm, not hardware |
| [Language Model Inference on FPGA with Integer-only Operations (Waterloo thesis, 2025)](https://openalex.org/W7235829058) | Integer-only BERT on FPGA, pipelined by batch, ≥ 10× faster than offloading the non-linear parts to the CPU |
| [Acceleration of Integer Transformer Models via Structured Resource Management (Waterloo, 2025)](https://openalex.org/W7235815609) | On-chip resource manager for integer BERT, aimed at low-bandwidth edge devices |
| [Fully fusion + integer-only, ICCD 2025](https://doi.org/10.1109/iccd65941.2025.00020) | Fuses linear and non-linear parts, removes the divisions left in earlier integer approaches |
| [Multi-FPGA with I-BERT, arXiv 2404.16158](https://arxiv.org/pdf/2404.16158) | RoBERTa-base on several FPGAs, using I-BERT quantization |

### 2.4. Non-linear functions in hardware (for the extension that moves softmax/LayerNorm/GELU to the PL)

NN-LUT (DAC 2022),
[DIFT: LayerNorm without division or rsqrt, *Electronics* 2026](https://doi.org/10.3390/electronics15174014),
SoftApprox (VLSI-TSA 2026), *Hardware Accelerator for Approximation-Based Softmax and Layer
Normalization* (*Electronics* 2025), *Custom Softmax with Parallel Online Normalization* (IEEE TVLSI
2026). Full titles and DOIs are in [screened-papers.csv](screened-papers.csv).

### 2.5. Hardware for the retrieval side of RAG

| Paper | Main idea |
|---|---|
| [Chameleon, VLDB 2024](https://doi.org/10.14778/3696435.3696439) | Vector search on FPGA, LLM on GPU; latency reduced 2.16× |
| [Exact nearest-neighbor search on energy-efficient FPGA, arXiv 2510.16736](https://arxiv.org/pdf/2510.16736) | Exact nearest-neighbor search on an energy-efficient FPGA |

These accelerate the **vector search** step, not the **vector generation** step (the encoder) as
the project does. The two steps complement each other.

### 2.6. Surveys worth citing

[Hardware Acceleration of LLMs: survey 2024](https://arxiv.org/html/2409.03384v1),
[Recent Developments in Transformer Inference on FPGA: survey 2026](https://arxiv.org/pdf/2609.01212),
*Understanding the Potential of FPGA-based Spatial Acceleration for LLM Inference* (ACM TRETS 2024).

## 3. Positioning of the project

**Already done by others** (must not be claimed as new): BERT on FPGA, INT8 / integer-only BERT
on FPGA, QKV GEMM on **the KV260 itself** (at least 3 works in 2025–2026, two of them ⚠),
hardware softmax/LayerNorm.

**Remaining gaps** (according to this survey):

1. **An encoder producing sentence embeddings for RAG** on an FPGA: no paper found.
2. **A multilingual model (including Vietnamese)** on an FPGA: none found in OpenAlex; the closest
   work there does BETO in Spanish (⚠). **Superseded by the web search of 2026-12-20 (section 6):**
   Bhasha-Rupantarika runs a multilingual translation model (NLLB-200) on a ZCU104, so only
   *multilingual sentence embeddings* remain a gap, not multilingual transformers in general.
3. **A bit-exact golden-model method** (a `Fixed` type that checks bit widths like registers) as
   the reference for hand-written RTL: the KV260 papers all use HLS and describe no bit-exact
   reference model.
4. **Calibration-free dynamic per-token / per-channel quantization**, judged by embedding cosine
   (0.998) rather than classification accuracy.
5. **All 6 matrix products of a layer** on one RTL GEMM engine at 200 MHz, against KV260 papers
   that do only QKV or only attention at 100 MHz (frequency to be confirmed in the full text).

Suggested positioning sentence for the report (only after the full-text check required by
decision 0005):

> To the best of our survey, this is the first work that accelerates a multilingual
> sentence-embedding model for RAG retrieval on an edge FPGA (KV260), with RTL verified bit-exact
> against an integer reference model.

**Required in the evaluation** to compare with the papers above: end-to-end latency and PL-only
latency; an ARM-only baseline on the same board (ONNX Runtime INT8 on the Cortex-A53); resources
and MHz; power (fps/W or mJ/sentence, since FQ-BERT and ELBERT report in these units); retrieval
quality (Recall@k, MRR), not only cosine.

## 4. Papers to read in full (through the HCMUT library)

In order of priority; check: board, MHz, scope on the PL, latency, resources, power.

1. Li & Chen 2025, arXiv 2503.16731 (open, readable now)
2. ⚠ BETO/BERT KV260 thesis, U. Distrital 2026 (university's open repository)
3. ⚠ Vector-level pipelined attention, IEEE IoT-J 2026, `10.1109/jiot.2026.3748879`
4. FQ-BERT, DATE 2021 (open on arXiv)
5. FQ MA-BERT, IEEE Access 2025, `10.1109/access.2025.3581957` (IEEE Access is open access)
6. The two Waterloo theses 2025 (UWSpace, open)
7. ICCD 2025, `10.1109/iccd65941.2025.00020`
8. ⚠ QFlash, IEEE TC 2026, `10.1109/tc.2026.3740849`
9. I-BERT (open)
10. Chameleon, VLDB 2024 (open)

## 5. Recent KV260 works read in full (added 2026-12-19)

Found by web search on 2026-12-19 (not part of the OpenAlex survey of 2026-11-27, so they do not
change its counts). Each was read in its full text (arXiv PDF or thesis PDF); the numbers below
are as published, with the table they come from. Cited in chapter 3 of the report
(`tab:related`).

| Work | Board, design | Model, precision | Result (as published) | Source of the numbers |
|---|---|---|---|---|
| Bekmyrza, *Language Model Inference on FPGA with Integer-only Operations*, M.A.Sc. thesis, U. Waterloo, 2025 ([PDF](https://uwspace.uwaterloo.ca/bitstreams/3a3b6d67-d8fa-4610-aca8-434aa68b1b2b/download)) | KV260 (and PYNQ-Z1), 250 MHz, 1,123 DSP (90 %), 63,946 LUT | I-BERT-base (RoBERTa-base, integer-only), whole encoder with softmax/LayerNorm/GELU in the PL, sequence of 32 tokens | 53.5 ms batch 1, 12 W measured on the board (Vivado: 5.5 W for the batched design); batch 4: 80 ms, 50 seq/s | Tables 5.9, 5.12, 5.13, 5.16, 5.18 |
| COBRA, arXiv 2504.16269v2 (Qiao et al., UC Irvine, 2025) | KV260 and ZCU102, Vitis HLS, 300 MHz | BERT-base binarized (W1A1), max length 512 | KV260: 846.28 GOPS, 4.07 W, 207.93 GOPS/W; 86K LUT, 45 DSP (Npe = 16) | Tables II, III |
| Hummingbird, arXiv 2507.03308v2, accepted at ICCAD 2025 (Li et al.) | KV260 and ZCU104, SpinalHDL (RTL), KV260 at 300 MHz | LLaMA3-8B decoding, 4-bit weights | KV260: 4.8 tokens/s, 3.81 W, 26K LUT, 179 DSP | Table V (last column) |
| TeLLMe v2, arXiv 2510.15926v2 (Qiao et al., UC Irvine, 2025) | KV260, Vitis HLS, 250 MHz | BitNet 0.73B, ternary weights, 8-bit activations | 143 tokens/s prefill, 25 tokens/s decode, 4.8 W; 98K LUT, 610 DSP | Tables 1, 3 |

Also checked and not cited: MIVE (arXiv 2606.17781) is a 28 nm ASIC normalization unit for
INT8 LLMs, not an FPGA design; *Automating Versatile Time-Series Analysis with Tiny Transformers
on Embedded FPGAs* (ISVLSI 2025) targets a Spartan-7 and one-layer models; EdgeLLM (arXiv
2407.21325) targets a VCU128, a data-centre board.

Consequence for the evaluation: the KV260 works report energy-based figures (GOPS/W,
tokens per joule or per watt), so phase 2 reports **energy per embedding** (J/embedding and
embeddings/J) on public datasets, measured on the K26 module.

## 6. Web search beyond OpenAlex (added 2026-12-20)

Web searches on 2026-12-20 (general web search covering arXiv, IEEE Xplore, ScienceDirect and
university repositories; queries: FPGA + Sentence-BERT/MiniLM/sentence embedding, KV260 + BERT,
FPGA + RAG embedding, multilingual transformer + FPGA, FCCM/FPL/FPGA edge transformer, integer-only
BERT on Zynq). Not part of the OpenAlex counts. The two works below were read in their arXiv HTML
full text (not the PDF); the others are leads seen only in search snippets.

| Work | What it is | Relevance |
|---|---|---|
| Lokhande et al., *Bhasha-Rupantarika: Algorithm-Hardware Co-design approach for Multilingual Neural Machine Translation*, arXiv 2510.10676, ISQED 2026 (arXiv journal reference) | NLLB-200 600M encoder-decoder translation; SystemVerilog RTL on a ZCU104 at 250 MHz (Table IV: 79.4K LUT, 8.12 W, 684.48 GOPS); INT4/FP4/FP8/BF16; which parts of the model run on the FPGA is not stated; Vietnamese not mentioned | **A multilingual transformer on an FPGA**: the report no longer says none exists (chapters 1 and 3 cite it). Translation, not embeddings |
| Li et al. (U. Sydney), *PLiC: Hard-Logic Conversion of Attention Networks…*, arXiv 2611.24381, v4 15 Dec 2026, no venue | Post-hoc conversion of a fine-tuned BERT-base (6 blocks) into integer tables, rules and wires; classification tasks (SST-2, AG News…); KV260 figures are analytic estimates (22-40 µs per 25-token sentence, 873 DSP), not measured; original weights replaced by fitted tables | KV260 + BERT family, but estimated only and the model is replaced; not cited in the report |

Leads not read (check before citing): T-OPU (UCLA thesis, overlay for quantized BERT on a Zynq
Z-7100, 200 MHz); *Enhancing Transformer Inference Efficiency on FPGA Through Fully Fusion and
Integer-Only Quantization* (IEEE Xplore 11311068, BERT on a Zynq Z-7100; possibly the ICCD 2025
paper of section 2.3); a layer-wise precision FPGA transformer paper (ScienceDirect 2026, ZCU104);
TATAA (arXiv 2411.03697, Alveo U280); ProTEA (Alveo U55C).

Result: still **no FPGA accelerator for a sentence-embedding model used for retrieval** was found.
Before a paper claims it, read the closest works in full (decision 0005).
