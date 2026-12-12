# 04. Cấu trúc report và nguồn nội dung

Report có 7 chương, mỗi chương một file trong `sections/`, và 2 phụ lục trong `appendix/`. Nội dung chủ yếu lấy từ
spec Markdown trong `docs/hw/`, nhưng **viết lại theo giọng report**, không chép nguyên văn. Các
chương 1–7 ban đầu được chuyển từ design specification LaTeX cũ (`docs/draft/`, đã bỏ, bản cuối ở
commit `95bce58`); cột "Lấy từ" ghi nguồn hiện tại.

## Dàn ý và nguồn

| Chương (file) | Nội dung | Lấy từ |
| --- | --- | --- |
| 1 Introduction (`01-introduction.tex`) | Motivation (embedding cho RAG trên FPGA biên), Problem Statement, Objectives and Scope, Contributions, Report Structure | report hiện tại (requirements Q1–Q9, phạm vi). Contributions: viết mới, chỉ ghi những gì đã làm xong. |
| 2 Background (`02-background.tex`) | Sentence embedding và RAG, kiến trúc encoder BERT/MiniLM, lượng tử hóa số nguyên, systolic array, nền tảng KV260 | `docs/guide/`, `docs/hw/02 - Architecture.md`. Phải viết thêm vì draft giả định người đọc đã biết. |
| 3 Related Work (`03-related-work.tex`) | Bộ tăng tốc transformer trên FPGA, lượng tử hóa transformer, tóm tắt và định vị đề tài | Section Related Work và bảng `tab:related` của draft ch1, `bib/references.bib` |
| 4 System Design (`04-system-design.tex`) | Tổng quan hệ thống, phân chia HW/SW, biểu diễn số, kiến trúc datapath, tổ chức bộ nhớ | `docs/hw/01 - Interface.md`, `docs/hw/02 - Architecture.md` |
| 5 Implementation (`05-implementation.tex`) | Golden model, các module RTL, phần mềm | spec từng block trong `docs/hw/`, `docs/hw/04 - Programming Model.md`, `model/numpy/README.md` |
| 6 Verification and Evaluation (`06-evaluation.tex`) | Phương pháp kiểm chứng, độ chính xác, timing và tài nguyên, hiệu năng, thảo luận | `docs/hw/05 - Verification Plan.md`, `model/report.md`, `hw/synth/reports/` |
| 7 Conclusion (`07-conclusion.tex`) | Tóm tắt, hạn chế, hướng phát triển | Viết mới. `docs/hw/06 - Open Issues.md` là nguồn cho Limitations và Future Work. |
| Phụ lục A Register Map (`appendix/a-register-map.tex`) | Bảng thanh ghi và các field | `docs/hw/03 - Register Map.md` |
| Phụ lục B Test Plan (`appendix/b-test-plan.tex`) | Toàn bộ test T01–T19, yêu cầu được kiểm, trạng thái | `docs/hw/05 - Verification Plan.md` |

## Mức chi tiết

- Report trình bày các block ở **mức tóm tắt**: vai trò, giao diện chính, cách hoạt động, kết quả.
  Bảng yêu cầu R1, R2, … đầy đủ nằm ở spec từng block trong `docs/hw/`. Report dẫn sang đó,
  hoặc đưa vào phụ lục nếu nhóm yêu cầu.
- Mỗi block nên có ít nhất một hình (hình TikZ trong `figures/`, hoặc lấy lại hình của draft cũ từ commit `95bce58`) và một câu nêu kết
  quả đo được (timing, tài nguyên) kèm nguồn.
- Không lặp một nội dung ở hai chương. Chương 4 nói *thiết kế là gì và tại sao*, chương 5 nói
  *hiện thực ra sao*, chương 6 nói *đo được gì*.

## Khi thêm chương hoặc section

- Thêm `\include{sections/<file>}` vào `main.tex` sau `\mainmatter`.
- Label theo mẫu ở `05-latex.md`.
- Cập nhật bảng dàn ý ở file này nếu cấu trúc thay đổi.
