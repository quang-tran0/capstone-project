# 04. Cấu trúc report và nguồn nội dung

Report có 7 chương, mỗi chương một file trong `sections/`, và 2 phụ lục trong `appendix/`. Nội dung chủ yếu lấy từ
`docs/draft/` (design specification), nhưng **viết lại theo giọng report**, không chép nguyên văn.

## Dàn ý và nguồn

| Chương (file) | Nội dung | Lấy từ |
| --- | --- | --- |
| 1 Introduction (`01-introduction.tex`) | Motivation (embedding cho RAG trên FPGA biên), Problem Statement, Objectives and Scope, Contributions, Report Structure | draft ch1 (motivation, requirements Q1–Q9, phạm vi). Contributions: viết mới, chỉ ghi những gì đã làm xong. |
| 2 Background (`02-background.tex`) | Sentence embedding và RAG, kiến trúc encoder BERT/MiniLM, lượng tử hóa số nguyên, systolic array, nền tảng KV260 | Kiến thức nền rải rác ở draft ch1–3 và `docs/guide/`. Phải viết thêm vì draft giả định người đọc đã biết. |
| 3 Related Work (`03-related-work.tex`) | Bộ tăng tốc transformer trên FPGA, lượng tử hóa transformer, tóm tắt và định vị đề tài | Section Related Work và bảng `tab:related` của draft ch1, `bib/references.bib` |
| 4 System Design (`04-system-design.tex`) | Tổng quan hệ thống, phân chia HW/SW, biểu diễn số, kiến trúc datapath, tổ chức bộ nhớ | draft ch2–3 (interface, architecture, budget) |
| 5 Implementation (`05-implementation.tex`) | Golden model, các module RTL, phần mềm | draft ch4–7 (các block), `model/numpy/README.md` |
| 6 Verification and Evaluation (`06-evaluation.tex`) | Phương pháp kiểm chứng, độ chính xác, timing và tài nguyên, hiệu năng, thảo luận | draft ch7–8, `model/report.md`, `hw/synth/reports/` |
| 7 Conclusion (`07-conclusion.tex`) | Tóm tắt, hạn chế, hướng phát triển | Viết mới. Phụ lục Open Issues của draft là nguồn cho Limitations và Future Work. |
| Phụ lục A Register Map (`appendix/a-register-map.tex`) | Bảng thanh ghi và các field | draft ch5 |
| Phụ lục B Test Plan (`appendix/b-test-plan.tex`) | Toàn bộ test T01–T19, yêu cầu được kiểm, trạng thái | draft ch7 |

## Mức chi tiết

- Report trình bày các block ở **mức tóm tắt**: vai trò, giao diện chính, cách hoạt động, kết quả.
  Bảng yêu cầu R1, R2, … đầy đủ và bảng thanh ghi chi tiết để ở spec. Report dẫn sang spec, hoặc
  đưa vào phụ lục nếu nhóm yêu cầu.
- Mỗi block nên có ít nhất một hình (dùng lại hình TikZ của draft nếu phù hợp) và một câu nêu kết
  quả đo được (timing, tài nguyên) kèm nguồn.
- Không lặp một nội dung ở hai chương. Chương 4 nói *thiết kế là gì và tại sao*, chương 5 nói
  *hiện thực ra sao*, chương 6 nói *đo được gì*.

## Khi thêm chương hoặc section

- Thêm `\include{sections/<file>}` vào `main.tex` sau `\mainmatter`.
- Label theo mẫu ở `05-latex.md`.
- Cập nhật bảng dàn ý ở file này nếu cấu trúc thay đổi.
