# 02. Hình thức trình bày

Các quyết định dưới đây nhóm đã chốt. Không tự đổi. Muốn đổi thì hỏi nhóm trước, rồi cập nhật file
này trong cùng lần sửa. Mỗi mục ghi kèm chỗ hiện thực để agent khác làm lại được.

Mẫu tham khảo về hình thức: `docs/sample-report/12202025_updated.pdf` (font, cỡ chữ, giãn dòng,
header). Mẫu tham khảo về bìa và hội đồng: các báo cáo Capstone khác trong `docs/sample-report/`.

## Trang và font

| Quyết định | Giá trị | Hiện thực ở |
| --- | --- | --- |
| Khổ giấy | A4 | `main.tex`: `\documentclass[a4paper,...]` |
| Một mặt hay hai mặt | Hai bản từ cùng một nguồn. **Bản nộp** `HK261-DAGD1-579.pdf` (`latexmk`, `make report`): `oneside, openany`, không có trang trắng, vì nhóm nộp PDF (quyết định 2026-12-12). **Bản in** `HK261-DAGD1-579-print.pdf` (`make report-print`): `twoside, openright`, chương mở ở trang phải (lẻ), chấp nhận trang trắng trước chương, để in hai mặt. | `main.tex` chọn theo tên job; `latexmkrc` (`REPORT_PRINT=1`) |
| Tên file PDF | `HK261-DAGD1-579.pdf` (bản nộp) và `HK261-DAGD1-579-print.pdf` (bản in): mã học kỳ, mã đồ án, số nhóm, theo cách khoa đặt tên các bài khóa trước (nhóm chốt ngày 2026-12-12) | `latexmkrc` (`$name`) và `\ReportPrintJob` trong `main.tex`: đổi thì đổi cả hai |
| Cỡ chữ thân bài | 12pt | `main.tex`: tùy chọn `12pt` |
| Font | Computer Modern tiếng Việt của `vntex` (`vnr`, `vnss`, `vntt`), như mẫu `12202025_updated.pdf`. Không dùng Latin Modern, Times hay font khác. | `main.tex`: `font=cm`, xử lý ở `preamble/report.sty` mục 1 |
| Giãn dòng | 1.5 (`\onehalfspacing`) trong thân bài. Footnote, float, caption giữ dòng đơn. | `main.tex`: `spacing=onehalf`, `report.sty` (gói `setspace`) |
| Đoạn văn | Không thụt đầu dòng, cách nhau một khoảng trắng (`parskip`). Không kết thúc đoạn bằng `\\`. | `report.sty` mục 2 |
| Cuối trang | `\raggedbottom`: trang dừng ở chỗ chữ hết, không giãn khoảng cách giữa các đoạn cho đầy trang (bản in `twoside` mặc định `\flushbottom`, tạo khoảng trắng lớn khi hình `[H]` bị đẩy sang trang sau) | `preamble/packages.tex` |
| Lề | Trái/phải 2.5 cm, trên 3.5 cm, dưới 2.5 cm | `report.sty` mục 2 (`geometry`) |
| Tab chương | Ô đen ghi số chương ở mép ngoài trang (`thumbs`) | `main.tex`: tùy chọn `thumbs` |
| Tiêu đề chương | Số chương to, căn phải; tên chương in hoa đậm, giãn chữ nhẹ | `report.sty` (`\titleformat{\chapter}`) |
| Đánh số | Tới `\subsubsection` (1.2.3). Hình, bảng, phương trình đánh theo chương (Figure 4.2). | `report.sty` mục 3–4 |
| Ngôn ngữ giao diện | Tiếng Anh (`english`, mặc định) | `main.tex` |

## Bìa (style `classic`)

Hiện thực ở `preamble/covers/classic.tex`, dữ liệu ở `preamble/metadata.tex`. Thứ tự từ trên xuống:

1. `VIETNAM NATIONAL UNIVERSITY HO CHI MINH CITY`, `HO CHI MINH CITY UNIVERSITY OF TECHNOLOGY`,
   `Faculty of Computer Science and Engineering`, căn giữa.
2. Logo BK.
3. `COMPUTER ENGINEERING PROJECT` (tên môn tiếng Anh chính thức, `\course`), rồi tựa đề giữa hai đường kẻ. Tựa đề dùng cỡ cố định
   17.28pt, không theo cỡ chữ thân bài, để không tràn lề ở 12pt. Khối tựa đề được căn giữa trang kể
   cả khi rộng hơn vùng chữ.
4. `MAJOR: COMPUTER ENGINEERING` và `COMMITTEE: 5CC COMPUTER ENGINEERING PROJECT`, căn giữa. Cách
   ghi hội đồng (mã + tên) theo các báo cáo mẫu ("2CC COMPUTER ENGINEERING", "4CC COMPUTER
   ENGINEERING PROJECT").
5. Khối thông tin căn giữa, nhãn căn phải:
   - `Supervisor:` Assoc. Prof. Dr. Pham Quoc Cuong
   - `Committee Members:` mỗi người một dòng, vai trò trong ngoặc ở cột thứ ba:
     Assoc. Prof. Dr. Tran Ngoc Thinh (Chair), B.Sc. Nguyen Thanh Loc (Secretary),
     M.Sc. Pham Kieu Nhat Anh (Member)
   - `Reviewer:` chỉ hiện khi đã có giảng viên phản biện (`\addreviewer`)
   - `Authors:` họ tên có dấu và MSSV của 3 thành viên
6. `Ho Chi Minh City, <tháng năm>` ở chân trang, **lấy tháng build** (không ghi `\date` cố định).
   Nhóm nộp bài vào tháng 12/2026.

Quy ước tên: tên giảng viên và hội đồng viết **không dấu**, học hàm/học vị theo tiếng Anh
(PGS. TS. → Assoc. Prof. Dr.; ThS. → M.Sc.; CN. → B.Sc.). Tên sinh viên viết **có dấu**. Không
đưa email lên bìa.

Thông tin hội đồng: Hội đồng 5CC, Đồ án môn học Kỹ thuật Máy tính, bảo vệ 07:30 ngày 05/01/2027
tại CS1, 5 đề tài.

## Header

Hiện thực ở `preamble/headers/classic.tex`.

- Logo BK cao 11 mm (phóng to từ 9 mm, 2026-12-12), rồi hai dòng
  `University of Technology, Ho Chi Minh City` và `Faculty of Computer Science and Engineering`.
- Chữ **đậm, font thường (roman)**, như mẫu `12202025_updated.pdf`. Không dùng font máy đánh chữ
  (`\ttfamily`).
- Không ghi tên chương hay section trên header.
- Một đường kẻ mảnh 0.3pt dưới header.
- Bản nộp (một mặt): mọi trang như trang lẻ. Bản in (hai mặt): trang chẵn đối xứng với trang lẻ,
  logo luôn nằm ở mép ngoài.
- `headheight` tự tính theo cỡ chữ (3 × cỡ chữ) để không bị cảnh báo của fancyhdr.

## Footer

Hiện thực ở `preamble/headers/classic.tex`, chữ ở `\footertext` trong `metadata.tex`.

- Phía trong (bên trái; ở bản in hai mặt thì bên phải trang chẵn):
  `Computer Engineering Project Report • Semester 1, 2026–2027`.
- Phía ngoài: số trang. Front matter dùng `Page iii` (số La Mã, không có tổng), phần chính dùng
  `Page x/y` (y = tổng số trang).
- Chữ cỡ `\footnotesize`, font thường. Một đường kẻ mảnh 0.3pt trên footer.
- **Không** dùng các chữ kiểu "Assignment for ...", không viết in hoa toàn bộ. Đây là capstone
  project, không phải bài tập lớn.
- Nhóm học chương trình tiếng Anh: mọi chữ trên bìa, header, footer viết bằng tiếng Anh.

## Front matter và thứ tự tài liệu

Hiện thực ở `main.tex` và `frontmatter/`. Thứ tự đã chốt:

1. Bìa (không đánh số)
2. Declaration: `\chapter*{Declaration}`, có trong mục lục. Một đoạn cam đoan, cuối trang ghi nơi,
   ngày và "The authors" kèm tên 3 thành viên. **Không** có bảng chữ ký, khung hay MSSV.
3. Acknowledgement
4. Abstract: kết thúc bằng một dòng `Keywords:` (4–6 từ khóa)
5. Table of Contents
6. List of Figures, List of Tables (tùy chọn `lists`)
7. List of Abbreviations (gói `acro`, layout `longtable`, chỉ hiện từ có dùng `\ac`). Không đặt
   bảng từ viết tắt riêng trong chương. Chỉ **hai cột**: từ viết tắt và dạng đầy đủ, xếp theo thứ
   tự chữ cái. **Không có cột số thứ tự** (nhóm chốt ngày 2026-12-12). Lý do: người đọc tra theo
   chữ cái; số thứ tự không mang thông tin và đổi mỗi khi thêm hoặc bớt một từ.
8. Các chương (sang số Ả Rập, bắt đầu từ `Page 1`)
9. References (`IEEEtran`, tiêu đề "References")
10. Appendices

Đánh số trang: `\frontmatter` (La Mã i, ii, …) đặt trước bìa, `\mainmatter` (Ả Rập) đặt ngay
trước chương đầu tiên. Không tự đánh số trang bằng tay.

Không có trang **Members & Workload** (nhóm đã bỏ). Không thêm lại bảng thành viên hay phân công
vào front matter.

## Bảng, hình, caption

- Caption bảng đặt **trên** bảng, caption hình đặt **dưới** hình. Nhãn "Table 1.2:" / "Figure
  1.2:" in đậm (`caption`, `labelfont=bf`).
- Bảng kẻ kiểu `booktabs` (`\toprule`, `\midrule`, `\bottomrule`), không kẻ dọc.
- Hình vẽ bằng TikZ theo quy ước của [07-figures.md](07-figures.md).

## Khối nhấn mạnh

- Câu hỏi nghiên cứu (Problem Statement, chương 1) đặt trong `quote`, in nghiêng (`\emph`). Không
  đóng hộp.
- **Không dùng hộp có nền màu hay viền màu (`tcolorbox`, `keybox`, `mdframed`) trong thân bài.**
  Lý do: báo cáo và bài báo khoa học hầu như không dùng hộp màu, nên trông giống sách giáo khoa
  hay slide. Hộp màu cũng in đen trắng xấu, và khó dùng nhất quán khi chỉ có một vài khối. Môi
  trường `keybox` vẫn có trong `report.sty`, nhưng report không dùng (nhóm chốt ngày 2026-12-12).
- Muốn nhấn một ý thì dùng câu văn, `\paragraph{...}` hoặc `\term{...}` cho thuật ngữ mới.
