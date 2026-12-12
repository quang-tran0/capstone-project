---
tags: [minilm, fpga, verification]
---

# Chương 15 — Kiểm chứng và độ chính xác

← [[14 - Độ rộng bit và ánh xạ lên FPGA]] | Tiếp: [[16 - Thuật ngữ]] →

## 15.1. Ba mức kiểm chứng

| Mức | Kiểm tra gì | Công cụ |
|---|---|---|
| Mô hình tham chiếu float | Mô hình PyTorch viết tay có khớp ONNX gốc không? | So sánh với chính đồ thị ONNX |
| Mô hình số nguyên | NumPy lệch PyTorch float32 bao nhiêu? | `model/main.py` → `report.md` |
| Từng khối riêng | Mỗi hàm số nguyên theo đúng công thức; mỗi kiểu dữ liệu theo đúng quy tắc | `test_numpy_model.py` |

## 15.2. Mô hình tham chiếu float

`model/float_ref/main.py` dựng lại MiniLM bằng PyTorch và nạp trọng số từ `model.onnx`. Để chắc chắn mô hình này đúng, đầu ra của nó được so sánh với chính đồ thị ONNX (chạy bằng `onnx.reference.ReferenceEvaluator`):

| So sánh | Sai số tuyệt đối lớn nhất |
|---|---|
| `last_hidden_state` | $1.4 \times 10^{-6}$ |
| Sentence embedding | $3.7 \times 10^{-7}$ |
| Một câu đứng riêng so với nằm trong batch có padding | $3.6 \times 10^{-7}$ |

Đây là sai số làm tròn của float32. Cấu trúc cũng khớp: GELU dùng `erf`, LayerNorm với $\varepsilon = 10^{-12}$ sau residual, position ID bắt đầu từ 0.

## 15.3. Số nguyên so với float: `report.md`

```bash
python model/main.py
```

Lệnh này hỏi câu truy vấn và các đoạn văn (nhấn Enter để dùng mặc định: 20 đoạn, 5 đoạn trong đó về luật dân sự), rồi ghi ra `model/report.md` gồm:

1. **Bảng tóm tắt:** thứ hạng có khớp không, sai số điểm, cosine embedding nhỏ nhất.
2. **Kết quả truy vấn** của mỗi mô hình: các đoạn văn xếp hạng theo cosine.
3. **Sai số điểm RAG:** cả hai điểm, sai số, thứ hạng; thứ hạng khác nhau được in đậm.
4. **Sai số sentence embedding** của từng câu.
5. **Sai số theo lớp:** tóm tắt qua 12 lớp, rồi bảng chi tiết cho từng bước trong mỗi lớp (Q, K, V, attention, dense, LayerNorm, GELU…).

### Công thức sai số

$$
e_d = 100 \cdot \frac{\lvert \hat{y}_d - y_d \rvert}{\max(y) - \min(y)}\ (\%)
$$

$\hat y$ là kết quả NumPy (đã đổi sang float), $y$ là PyTorch. Chia cho **khoảng giá trị** của cả tensor thay vì cho từng $y_d$ giúp tránh các tỉ lệ phần trăm khổng lồ khi $y_d$ gần 0 dù sai số thực tế nhỏ (từng có trường hợp ra 233% với điểm 0.004 lệch 0.009).

## 15.4. Kết quả

Câu truy vấn "Hợp đồng bị vô hiệu khi nào?", 20 đoạn văn mặc định:

| Đại lượng | INT8 với một scale cho mỗi tensor (thiết kế cũ) | Hiện tại |
|---|---|---|
| Cosine của sentence embedding | 0.847 – 0.914 | **0.9985 – 0.9997** |
| Sai số trung bình / lớn nhất của embedding | 7.1% / 25.6% | **0.33–0.78% / 1.3–3.7%** |
| Sai số điểm RAG lớn nhất | 0.087 | **0.012** |

**Thứ hạng:** top 3 giống hệt PyTorch (đều là các đoạn về luật dân sự). Có hai cặp đoạn văn đổi chỗ cho nhau; cả hai cặp đều có điểm PyTorch rất sát nhau (cách nhau 0.008 và 0.0009).

**Sai số qua các lớp:** sai số tăng từ lớp 0 đến lớp 11 và lớn nhất ở FFN của các lớp cuối (có chỗ sai số lớn nhất khoảng 9%). Sau mỗi LayerNorm, sai số giảm lại còn khoảng 1–1.7%.

| Lớp (đầu ra) | Sai số trung bình | Sai số lớn nhất | Cosine |
|---|---|---|---|
| embeddings | 0.065% | 0.36% | 0.99984 |
| lớp 0 | 0.060% | 0.35% | 0.99985 |
| lớp 5 | 0.18% | 1.05% | 0.99937 |
| lớp 11 | 0.28% | 3.51% | 0.99871 |
| pooling | 0.49% | 2.10% | 0.99935 |

## 15.5. Kiểm thử đơn vị

```bash
python -m unittest model.test_numpy_model -v
```

24 bài kiểm thử:

| Nhóm | Kiểm tra |
|---|---|
| `FixedTest` | Quy tắc độ rộng, trộn có dấu/không dấu, ba chế độ tràn, theo dõi `frac`, phép dịch có làm tròn, LUT, bộ chọn kênh |
| `ScaleTest` | Định dạng scale cấu hình được, lượng tử hóa với định dạng tùy chỉnh, `from_peak` so với float, tích và rescale, `pack` |
| `IntLayerNormTest` | So với LayerNorm float, scale đầu vào triệt tiêu, hàng hằng cho ra $\beta$ |
| `ArithmeticTest` | rsqrt, nghịch đảo, lượng tử hóa, softmax, GELU, Linear, pooling, cosine so với float |
| `EndToEndTest` | Toàn bộ mô hình so với PyTorch (cần `model.onnx`) |

## 15.6. Tái cấu trúc khớp từng bit

Khi mô hình chuyển từ mảng `int64` sang các kiểu `Fixed`/`Scale`, mọi đầu ra và trace trung gian (273 tensor, kể cả một batch có padding) được lưu lại trước và so sánh sau: **giống hệt đến từng bit**. Hãy dùng cùng phương pháp này cho mọi thay đổi sau này của mô hình mà không nhằm thay đổi kết quả.

---

← [[14 - Độ rộng bit và ánh xạ lên FPGA]] | Tiếp: [[16 - Thuật ngữ]] →
