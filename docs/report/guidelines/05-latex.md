# 05. Quy ước LaTeX

## File nào chứa gì

| File | Nội dung | Sửa khi |
| --- | --- | --- |
| `main.tex` | Class, tùy chọn template, thứ tự front matter, các chương, tài liệu tham khảo | Đổi cấu trúc tài liệu |
| `preamble/metadata.tex` | Trường, khoa, môn, học kỳ, tựa đề, giảng viên, hội đồng, phản biện, thành viên, chữ footer | Đổi thông tin bìa, footer |
| `preamble/report.sty` | Toàn bộ template: font, lề, heading, caption, header/footer, bìa | Hiếm khi. Hỏi trước. |
| `preamble/covers/classic.tex` | Bố cục bìa | Đổi bố cục bìa |
| `preamble/headers/classic.tex` | Header và footer | Đổi header, footer |
| `preamble/abbreviations.tex` | Từ viết tắt (`\abbreviation{key}{SHORT}{Long form}`) | Dùng từ viết tắt mới |
| `preamble/notation.tex` | Ký hiệu toán (`\notation{$x$}{Meaning}`) cho List of Symbols | Dùng ký hiệu mới |
| `frontmatter/*.tex` | Declaration, acknowledgement, abstract, members | Đổi front matter |
| `sections/NN-*.tex` | Một chương một file | Viết nội dung |
| `appendix/*.tex` | Phụ lục | |
| `bib/references.bib` | Tài liệu tham khảo | Thêm trích dẫn (xem `01-integrity.md`) |
| `figures/` | Ảnh (PNG/PDF) và logo | Thêm hình |

Thông tin trên bìa và footer chỉ sửa ở `metadata.tex`, không viết cứng trong file khác. Trong
thân bài dùng `\thecourse`, `\theinstructor`, … thay vì gõ lại.

## Label và tham chiếu

- Tiền tố: `sec:` (chương, section), `tab:`, `fig:`, `eq:`, `app:`, `lst:`.
- Tham chiếu bằng `\cref{...}` (tự thêm "Figure", "Table", "Section"). Không gõ tay "Figure 3".
- Label đặt ngay sau `\caption` hoặc `\chapter`/`\section`.

## Từ viết tắt

- Khai báo trong `preamble/abbreviations.tex`, dùng `\ac{key}` trong văn bản. Lần đầu tự in dạng đầy
  đủ, các lần sau in dạng ngắn. Số nhiều dùng `\acp{key}`.
- Danh sách 32 từ đã dùng trong draft nằm ở `docs/draft/preamble/abbreviations.tex`. Chép mục cần
  dùng sang report khi chuyển nội dung.
- Chỉ từ có dùng `\ac` mới hiện trong List of Abbreviations.

## Macro cho tên kỹ thuật

Report chưa có các macro này. Khi chuyển nội dung từ draft sang, chép
`docs/draft/preamble/macros.tex` vào `preamble/` của report rồi `\input` nó trong `main.tex`:

| Macro | Dùng cho | Ví dụ |
| --- | --- | --- |
| `\module{}` | tên module RTL | `\module{systolic_array}` |
| `\sig{}` | cổng, tín hiệu | `\sig{step_en}` |
| `\param{}` | tham số RTL | `\param{ROWS}` |
| `\reg{}` | thanh ghi, trường thanh ghi | `\reg{CTRL.START}` |
| `\file{}` | đường dẫn trong repo | `\file{model/numpy/}` |
| `\hex{}` | số hex | `\hex{1F}` |
| `\qf{}` | định dạng fixed-point | `\qf{16}` → Q.16 |

## Hình

- Ảnh bitmap để trong `figures/`, gọi `\includegraphics[width=...\linewidth]{name}` (không ghi đuôi
  file).
- Hình TikZ của draft nằm ở `docs/draft/figures/*.tex`, dùng style `docs/draft/preamble/figstyle.tex`
  và quy ước `docs/draft/FIGURES.md`. Muốn dùng lại thì chép cả file hình lẫn style cần thiết.
- Hình rộng hơn vùng chữ là lỗi: kiểm tra `Overfull \hbox` trong log.

## Tài liệu tham khảo

- `\cite{key}`. Kiểu `IEEEtran`, đánh số theo thứ tự xuất hiện.
- Hai dòng `\bibliographystyle{IEEEtran}` và `\bibliography{bib/references}` trong `main.tex` đang
  bị comment. Bỏ comment khi có `\cite` đầu tiên, nếu không BibTeX báo lỗi "I found no \citation
  commands".
- Trước `\bibliography` có `\renewcommand{\bibname}{References}`. Không thêm `\addcontentsline` cho
  References (template đã tự thêm).

## Chế độ build

- `final` (mặc định): bản nộp, không hiện `\todo`/`\note`.
- `draft`: hiện ghi chú bên lề, watermark DRAFT và `\listoftodos`. Thêm `draft` vào tùy chọn
  `\usepackage[...]{preamble/report}` khi cần xem, nhưng **bản nộp phải là `final`**.

## Bẫy đã gặp

- `titlesec` định nghĩa lại `\thetitle` thành số của heading hiện tại. Muốn lấy tựa đề tài liệu thì
  dùng `\csname @title\endcsname`.
- Phần lớn đường dẫn có dấu cách (`Capstone Project`). Script phải để đường dẫn trong ngoặc kép.
- pdfLaTeX không tự tạo thư mục con trong `build/`. `latexmkrc` đã lo việc này, đừng gọi
  `pdflatex` trực tiếp.
