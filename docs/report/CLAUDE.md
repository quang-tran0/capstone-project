# Hướng dẫn cho agent viết và sửa report

Áp dụng cho mọi thay đổi trong `docs/report/`: nội dung chương, front matter, template
(`preamble/`), hình, tài liệu tham khảo. Report là báo cáo Capstone Project của nhóm, viết bằng
tiếng Anh, build bằng pdfLaTeX + BibTeX.

## Phải đọc trước khi làm

Đọc theo thứ tự. Mỗi file ngắn, và mọi quy tắc trong đó đều là quyết định nhóm đã chốt:

1. [guidelines/01-integrity.md](guidelines/01-integrity.md): nguồn số liệu, trích dẫn, những gì
   không được bịa. **Bắt buộc với mọi việc.**
2. [guidelines/02-appearance.md](guidelines/02-appearance.md): bố cục trang, font, bìa, header,
   footer, front matter, đánh số trang. Đọc khi đụng vào `main.tex`, `preamble/`, `frontmatter/`.
3. [guidelines/03-writing-style.md](guidelines/03-writing-style.md): văn phong và cách trình bày
   chữ, bảng, hình. Đọc khi viết hoặc sửa chữ.
4. [guidelines/04-structure.md](guidelines/04-structure.md): dàn ý các chương, và lấy nội dung từ
   đâu (`docs/hw/`, `model/`, `hw/synth/reports/`).
5. [guidelines/05-latex.md](guidelines/05-latex.md): file nào chứa gì, macro, label, hình, từ viết
   tắt, tài liệu tham khảo.
6. [guidelines/06-checklist.md](guidelines/06-checklist.md): build, kiểm tra, báo cáo kết quả.
   **Chạy trước khi báo là xong.**
7. [guidelines/07-figures.md](guidelines/07-figures.md): quy tắc vẽ hình TikZ và cách render từng
   hình để kiểm tra (`tools/render_figures.sh`). Đọc khi vẽ hoặc sửa hình.

## Quy tắc vàng

- Không bịa số liệu, sự kiện, trích dẫn hay chi tiết về người thật. Chưa có thông tin thì để
  `\todo{...}` hoặc `\note{...}` và báo lại cho người yêu cầu.
- Không tự đổi các quyết định trình bày trong `02-appearance.md`. Muốn đổi thì hỏi trước. Nhóm
  quyết định khác đi thì cập nhật file đó ngay trong cùng lần sửa.
- Chưa rõ yêu cầu thì hỏi, không đoán.
- Không commit hay push nếu không được yêu cầu. Commit chỉ đứng tên chủ repo, không thêm
  `Co-Authored-By` hay bất kỳ dòng ghi công AI nào (xem `CLAUDE.md` ở gốc repo).

## Khi nhóm đưa ra yêu cầu mới

Một yêu cầu có tính lặp lại (kiểu "từ giờ header phải...", "đừng bao giờ viết...") thì ghi vào
file guideline phù hợp trong cùng lần sửa, kèm lý do ngắn nếu có. Agent sau sẽ không biết những gì
chỉ được nói trong chat.

## Nguồn nội dung kỹ thuật

Design specification LaTeX cũ (`docs/draft/`) đã bị bỏ; bản cuối nằm ở commit `95bce58`. Spec của
hệ thống và từng block giờ là Markdown trong `docs/hw/` (xem `docs/hw/00 - Hardware Index.md`),
và là nguồn nội dung kỹ thuật cho report. Report viết lại theo giọng báo cáo, không chép nguyên văn.
