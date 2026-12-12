# 01. Liêm chính học thuật và nguồn số liệu

Đây là luật cứng. Vi phạm ở đây nặng hơn mọi lỗi trình bày.

## Số liệu chỉ lấy từ nguồn trong repo

| Loại số liệu | Nguồn duy nhất |
| --- | --- |
| Timing (WNS/TNS/WHS/THS), clock | `hw/synth/reports/<block>/timing_target.rpt` |
| Tài nguyên (LUT, FF, DSP, BRAM, URAM) | `hw/synth/reports/<block>/utilization.rpt`, `utilization_hier.rpt` |
| Trạng thái module | `docs/hw/00 - Hardware Index.md` |
| Độ chính xác (cosine, sai số) | `model/report.md`, chạy `model/main.py` |
| Định dạng số, độ rộng bit | `model/numpy/` (golden model), `docs/guide/` |
| Thông số mô hình MiniLM | `docs/hw/02 - Architecture.md`, `model/numpy/README.md`, model card (đã cite là `hf2021minilmmodel`) |
| Timing, tài nguyên của cả hệ thống (PS + DMA + core) | `hw/synth/reports/system/` (dựng bằng `hw/bd/build_system.tcl`) |
| Đo trên board (latency, bit-exact, cosine), so sánh với CPU laptop | `sw/results/*.json`, `sw/results/*.txt` (tạo bằng `sw/host/bench.py`, `rag_demo.py`, `console_setup.py`) |
| Số liệu của công trình khác | Chỉ đúng như bài gốc công bố, kèm điều kiện đo (bảng `tab:related-results`) |

Bảng số đo trong chương 6 được sinh tự động từ `sw/results/` bằng `sw/host/report_tables.py`
vào `docs/report/tables/`; không sửa tay các file đó, đo lại thì chạy lại script. Số đo trên
laptop dao động giữa các lần chạy, chỉ trích đúng file kết quả hiện tại.

- Tính tỷ lệ phần trăm thì lấy mẫu số từ chính report Vivado (tổng tài nguyên của
  `xck26-sfvc784-2LV-c`), không lấy theo trí nhớ.
- Số đã chép vào report phải khớp với nguồn hiện tại. Thấy report tổng hợp mới hơn số đang ghi thì
  báo lại, không tự chọn bên nào đúng.
- Ước lượng (ví dụ thời gian chạy end-to-end) phải ghi rõ là ước lượng, kèm giả định.
- Kết quả chưa đo trên board thật thì không viết như đã đo. Timing sau place-and-route **không
  phải** kiểm thử trên board.
- Kết quả chỉ đúng trên tập kiểm thử hiện có thì viết đúng phạm vi đó (ví dụ "on the sentences
  evaluated so far"). Không khái quát hóa.

## Trích dẫn

- Chỉ cite tài liệu đã kiểm chứng được là có thật: tìm thấy trên DOI, arXiv, trang nhà xuất bản
  hoặc tài liệu của hãng. Không tìm thấy thì không cite, kể cả khi "nhớ là có".
- Chỉ cite cho đúng nội dung tài liệu đó viết. Không gán cho một paper kết luận mà nó không đưa ra.
- So sánh với công trình khác (bảng Related Work) thì chỉ dùng con số paper đó công bố, ghi rõ
  điều kiện (board, độ chính xác, mô hình). Không quy đổi sang đơn vị khác nếu paper không cho đủ
  dữ liệu.
- Tài liệu mới thêm vào `bib/references.bib` phải đủ trường (author, title, venue/publisher, year,
  DOI hoặc URL). Thiếu trường nào thì để trống, không điền bừa (ví dụ không bịa số trang).
- Đã loại khỏi danh sách vì không xác minh được: một paper IoT-J 2026 về KV260, một luận văn về
  BETO, QFlash. Không thêm lại nếu chưa tìm được nguồn gốc.

## Không bịa chi tiết về người

- Acknowledgement, Declaration: không thêm tên người, lab, đơn vị tài trợ, người cho mượn board nếu
  nhóm chưa cung cấp. Để `\note{...}` hỏi lại.
- Không dùng đại từ giới tính cho người thật (thầy hướng dẫn, hội đồng). Viết theo cách tránh đại
  từ.
- Tên, học hàm, vai trò hội đồng lấy đúng như nhóm cung cấp (xem `02-appearance.md`, mục Bìa).

## Khi thiếu thông tin

Dùng `\todo{...}` (việc phải làm) hoặc `\note{...}` (câu hỏi cho nhóm). Hai macro này chỉ hiện
trong chế độ `draft` và được liệt kê ở `\listoftodos`. Báo lại danh sách chỗ còn thiếu trong câu
trả lời.
