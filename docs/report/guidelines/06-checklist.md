# 06. Kiểm tra trước khi báo xong

## Build

Chạy trong `docs/report/`:

```bash
latexmk                         # ra HK261-DAGD1-579.pdf (bản nộp, một mặt), file phụ trong build/
chktex -q -l .chktexrc main.tex # lint
```

Rồi kiểm tra log `build/HK261-DAGD1-579.log`:

```bash
grep -c '^!' build/HK261-DAGD1-579.log                 # phải là 0
grep -i 'undefined' build/HK261-DAGD1-579.log          # không có reference/citation undefined
grep 'Overfull' build/HK261-DAGD1-579.log              # không có hộp tràn mới
grep -i 'warning' build/HK261-DAGD1-579.blg            # BibTeX không cảnh báo
```

`latexmk` trả về 0 chưa đủ, phải xem log.

Sửa bố cục, header, footer hay tab chương thì build cả bản in hai mặt (`REPORT_PRINT=1 latexmk`,
hoặc `make report-print` ở gốc repo, ra `HK261-DAGD1-579-print.pdf`, log ở `build/print/HK261-DAGD1-579-print.log`)
và kiểm tra log đó như trên.

## Xem bằng mắt

Sửa bố cục, bìa, header, footer, font, hình hay bảng thì render trang liên quan ra PNG rồi xem:

```bash
pdftoppm -r 70 -png -f <trang> -l <trang> HK261-DAGD1-579.pdf <thư mục tạm>/page
```

Kiểm tra: không tràn lề, header/footer đúng như `02-appearance.md`, số trang đúng (La Mã ở front
matter, `Page x/y` ở phần chính), mục lục đủ mục. `HK261-DAGD1-579.pdf` không có trang trắng nào;
`HK261-DAGD1-579-print.pdf` có chương mở ở trang lẻ.

## Checklist nội dung

- [ ] Mọi con số có nguồn trong repo và khớp với nguồn hiện tại (`01-integrity.md`)
- [ ] Mọi `\cite` trỏ tới tài liệu đã kiểm chứng, đúng nội dung tài liệu đó viết
- [ ] Không thêm chi tiết về người mà nhóm chưa cung cấp
- [ ] Chương có đoạn mở đầu, mỗi bảng/hình có câu dẫn và `\cref` (`03-writing-style.md`)
- [ ] Chính tả Mỹ, thuật ngữ đúng bảng thuật ngữ
- [ ] Từ viết tắt khai báo trong `abbreviations.tex`, dùng `\ac`
- [ ] Không thay đổi quyết định trình bày nào mà nhóm chưa duyệt
- [ ] Yêu cầu mới có tính lặp lại đã được ghi vào guideline phù hợp
- [ ] Không còn `\todo`/`\note` bị quên. Những cái cố ý để lại thì liệt kê trong câu trả lời.

## Báo cáo kết quả

Trong câu trả lời cho người yêu cầu, nói rõ:

- Đã sửa những file nào, thay đổi gì (ngắn gọn).
- Kết quả build: lỗi, cảnh báo còn lại, trang nào đã render để xem.
- Những chỗ còn thiếu thông tin hoặc cần nhóm quyết định.
- Bước nào chưa làm được và lý do. Không nói "đã kiểm tra" nếu chưa chạy.

## Commit

Chỉ commit khi được yêu cầu. Commit đứng tên chủ repo, **không** thêm `Co-Authored-By` hay dòng
ghi công AI. Không commit `build/`, `*.synctex.gz`.
