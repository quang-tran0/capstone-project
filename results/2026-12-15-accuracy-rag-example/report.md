# So sánh NumPy (integer) với PyTorch (float32)

| Mục | Giá trị |
| :--- | :--- |
| Query | chó là động vật như thế nào? |
| Số token của query | 10 |
| Số passage | 21 |
| Trọng số | `model.onnx` (cả hai model, cùng tokenizer) |
| Thứ hạng giống nhau | **Không** |
| Sai số score tuyệt đối (mean / max) | 0.00456 / 0.01058 |
| Cosine embedding nhỏ nhất (PyTorch vs NumPy) | 0.998461 |

## 1. Kết quả query

### PyTorch (float32)

| Hạng | # | Cosine | Passage |
| ---: | ---: | ---: | :--- |
| 1 | 21 | 0.73892 | Chó là động vật có vú được con người thuần hóa từ hàng nghìn năm trước. Chúng có khứu giác rất nhạy, trung thành với chủ và dễ huấn luyện, nên thường được nuôi để giữ nhà, chăn gia súc, tìm kiếm cứu nạn hoặc làm bạn đồng hành trong gia đình. |
| 2 | 12 | 0.33803 | Phở bò Hà Nội nổi tiếng với nước dùng trong, được ninh nhiều giờ từ xương bò cùng quế, hồi, thảo quả và gừng nướng. Bát phở ngon cần bánh phở mềm, thịt bò thái mỏng và thêm hành lá, rau thơm khi ăn. |
| 3 | 18 | 0.17463 | Mèo là loài vật ngủ rất nhiều, trung bình từ mười hai đến mười sáu tiếng mỗi ngày. Chúng thường hoạt động mạnh vào lúc sáng sớm và chiều tối, phần còn lại trong ngày dành để nghỉ ngơi và chải lông. |
| 4 | 20 | 0.14595 | Python là ngôn ngữ lập trình phổ biến trong học máy nhờ cú pháp dễ đọc và hệ sinh thái thư viện phong phú. Các thư viện như NumPy, PyTorch và scikit-learn giúp xây dựng, huấn luyện và đánh giá mô hình nhanh chóng. |
| 5 | 11 | 0.09290 | Hôm nay trời mưa từ sáng sớm nên tôi quyết định ở nhà đọc sách. Tôi pha một ấm trà nóng, ngồi cạnh cửa sổ nghe tiếng mưa rơi và đọc hết cuốn tiểu thuyết mà bạn tặng từ tháng trước. |
| 6 | 2 | 0.07633 | Giao thức AXI4 tách kênh địa chỉ, dữ liệu và phản hồi, nên master có thể phát nhiều giao dịch outstanding mà không cần chờ giao dịch trước hoàn tất. Mỗi giao dịch mang một ID, và slave được phép trả kết quả không theo thứ tự giữa các ID khác nhau. |
| 7 | 9 | 0.04172 | Di sản thừa kế được chia theo di chúc nếu người chết để lại di chúc hợp pháp. Khi không có di chúc hoặc di chúc không hợp pháp, di sản được chia theo pháp luật cho những người thừa kế cùng hàng, trong đó hàng thứ nhất gồm vợ, chồng, cha mẹ và con của người chết. |
| 8 | 13 | 0.03259 | Đội tuyển bóng đá Việt Nam giành chiến thắng trong trận chung kết sau khi ghi bàn quyết định ở những phút cuối. Hàng nghìn cổ động viên đổ ra đường ăn mừng, cờ đỏ sao vàng rợp khắp các tuyến phố trung tâm. |
| 9 | 19 | 0.02980 | Thành phố Hồ Chí Minh thường xuyên bị ngập khi triều cường dâng cao kết hợp với mưa lớn. Nhiều tuyến đường biến thành sông, xe máy chết máy giữa đường và người dân phải chờ nước rút mới có thể đi tiếp. |
| 10 | 6 | 0.02393 | Theo Bộ luật Dân sự, hợp đồng là sự thỏa thuận giữa các bên về việc xác lập, thay đổi hoặc chấm dứt quyền, nghĩa vụ dân sự. Hợp đồng có hiệu lực từ thời điểm giao kết, trừ khi các bên có thỏa thuận khác hoặc luật có quy định khác về thời điểm có hiệu lực. |
| 11 | 16 | 0.01506 | Để giữ sức khỏe, mỗi người nên uống đủ nước, ngủ từ bảy đến tám tiếng mỗi đêm và tập thể dục đều đặn. Chế độ ăn nhiều rau xanh, hạn chế đồ ngọt và đồ chiên rán cũng giúp giảm nguy cơ mắc các bệnh mãn tính. |
| 12 | 3 | 0.00032 | Systolic array là lưới các phần tử xử lý, mỗi phần tử nhân hai số INT8 rồi cộng dồn vào thanh ghi 32 bit. Dữ liệu chảy qua mảng theo nhịp clock nên phép nhân ma trận lớn được chia thành các tile và tận dụng tối đa DSP trên FPGA. |
| 13 | 15 | -0.01039 | Vịnh Hạ Long ở Quảng Ninh có gần hai nghìn hòn đảo đá vôi với nhiều hang động đẹp. Nơi đây được UNESCO công nhận là di sản thiên nhiên thế giới và thu hút du khách bằng các chuyến du thuyền ngủ đêm trên vịnh. |
| 14 | 7 | -0.01112 | Người nào có lỗi cố ý hoặc vô ý xâm phạm tính mạng, sức khỏe, danh dự, nhân phẩm, uy tín, tài sản hoặc quyền, lợi ích hợp pháp khác của người khác mà gây thiệt hại thì phải bồi thường. Thiệt hại được bồi thường toàn bộ và kịp thời, trừ trường hợp các bên có thỏa thuận khác. |
| 15 | 17 | -0.01181 | Học sinh lớp mười hai đang tập trung ôn tập cho kỳ thi tốt nghiệp trung học phổ thông. Nhiều trường tổ chức thi thử, còn phụ huynh thì chuẩn bị bữa ăn đầy đủ dinh dưỡng để con có sức khỏe tốt trong mùa thi. |
| 16 | 1 | -0.02714 | Đồ án dùng bo mạch Kria KV260 để tăng tốc mô hình nhúng câu MiniLM. Phần mềm trên ARM gửi token xuống phần cứng qua AXI, bộ tăng tốc tính toàn bộ 12 lớp encoder rồi trả về vector 384 chiều để so khớp với cơ sở dữ liệu văn bản. |
| 17 | 10 | -0.03057 | Giao dịch dân sự do người chưa thành niên xác lập, thực hiện mà theo quy định phải có người đại diện đồng ý nhưng lại không có sự đồng ý đó thì có thể bị Tòa án tuyên bố vô hiệu theo yêu cầu của người đại diện. Khi giao dịch vô hiệu, các bên phải hoàn trả cho nhau những gì đã nhận. |
| 18 | 4 | -0.03863 | Sau bước place-and-route, Vivado tạo báo cáo timing cho từng đường dữ liệu. Kỹ sư cần kiểm tra worst negative slack của setup, hold và pulse width; nếu slack âm thì phải thêm tầng pipeline hoặc tối ưu lại logic thay vì giảm tần số clock. |
| 19 | 14 | -0.05272 | Giá vàng trong nước tăng mạnh theo xu hướng của thị trường thế giới khi nhà đầu tư tìm đến kênh trú ẩn an toàn. Chênh lệch giữa giá mua và giá bán cũng bị nới rộng, khiến người mua ngắn hạn dễ chịu lỗ. |
| 20 | 5 | -0.07790 | Lượng tử hóa INT8 thay số thực 32 bit bằng số nguyên 8 bit kèm hệ số tỉ lệ. Cách này giảm bốn lần dung lượng trọng số, tiết kiệm băng thông bộ nhớ và cho phép mỗi khối DSP thực hiện nhiều phép nhân hơn, đổi lại một sai số nhỏ so với mô hình gốc. |
| 21 | 8 | -0.10562 | Thời hiệu khởi kiện để yêu cầu Tòa án giải quyết tranh chấp hợp đồng là ba năm, kể từ ngày người có quyền yêu cầu biết hoặc phải biết quyền và lợi ích hợp pháp của mình bị xâm phạm. Hết thời hiệu, người khởi kiện có thể mất quyền yêu cầu Tòa án bảo vệ. |

### NumPy (integer)

| Hạng | # | Cosine | Passage |
| ---: | ---: | ---: | :--- |
| 1 | 21 | 0.73648 | Chó là động vật có vú được con người thuần hóa từ hàng nghìn năm trước. Chúng có khứu giác rất nhạy, trung thành với chủ và dễ huấn luyện, nên thường được nuôi để giữ nhà, chăn gia súc, tìm kiếm cứu nạn hoặc làm bạn đồng hành trong gia đình. |
| 2 | 12 | 0.33496 | Phở bò Hà Nội nổi tiếng với nước dùng trong, được ninh nhiều giờ từ xương bò cùng quế, hồi, thảo quả và gừng nướng. Bát phở ngon cần bánh phở mềm, thịt bò thái mỏng và thêm hành lá, rau thơm khi ăn. |
| 3 | 18 | 0.16965 | Mèo là loài vật ngủ rất nhiều, trung bình từ mười hai đến mười sáu tiếng mỗi ngày. Chúng thường hoạt động mạnh vào lúc sáng sớm và chiều tối, phần còn lại trong ngày dành để nghỉ ngơi và chải lông. |
| 4 | 20 | 0.14334 | Python là ngôn ngữ lập trình phổ biến trong học máy nhờ cú pháp dễ đọc và hệ sinh thái thư viện phong phú. Các thư viện như NumPy, PyTorch và scikit-learn giúp xây dựng, huấn luyện và đánh giá mô hình nhanh chóng. |
| 5 | 11 | 0.08655 | Hôm nay trời mưa từ sáng sớm nên tôi quyết định ở nhà đọc sách. Tôi pha một ấm trà nóng, ngồi cạnh cửa sổ nghe tiếng mưa rơi và đọc hết cuốn tiểu thuyết mà bạn tặng từ tháng trước. |
| 6 | 2 | 0.07260 | Giao thức AXI4 tách kênh địa chỉ, dữ liệu và phản hồi, nên master có thể phát nhiều giao dịch outstanding mà không cần chờ giao dịch trước hoàn tất. Mỗi giao dịch mang một ID, và slave được phép trả kết quả không theo thứ tự giữa các ID khác nhau. |
| 7 | 9 | 0.04114 | Di sản thừa kế được chia theo di chúc nếu người chết để lại di chúc hợp pháp. Khi không có di chúc hoặc di chúc không hợp pháp, di sản được chia theo pháp luật cho những người thừa kế cùng hàng, trong đó hàng thứ nhất gồm vợ, chồng, cha mẹ và con của người chết. |
| 8 | 13 | 0.03378 | Đội tuyển bóng đá Việt Nam giành chiến thắng trong trận chung kết sau khi ghi bàn quyết định ở những phút cuối. Hàng nghìn cổ động viên đổ ra đường ăn mừng, cờ đỏ sao vàng rợp khắp các tuyến phố trung tâm. |
| 9 | 19 | 0.02771 | Thành phố Hồ Chí Minh thường xuyên bị ngập khi triều cường dâng cao kết hợp với mưa lớn. Nhiều tuyến đường biến thành sông, xe máy chết máy giữa đường và người dân phải chờ nước rút mới có thể đi tiếp. |
| 10 | 6 | 0.01559 | Theo Bộ luật Dân sự, hợp đồng là sự thỏa thuận giữa các bên về việc xác lập, thay đổi hoặc chấm dứt quyền, nghĩa vụ dân sự. Hợp đồng có hiệu lực từ thời điểm giao kết, trừ khi các bên có thỏa thuận khác hoặc luật có quy định khác về thời điểm có hiệu lực. |
| 11 | 16 | 0.01108 | Để giữ sức khỏe, mỗi người nên uống đủ nước, ngủ từ bảy đến tám tiếng mỗi đêm và tập thể dục đều đặn. Chế độ ăn nhiều rau xanh, hạn chế đồ ngọt và đồ chiên rán cũng giúp giảm nguy cơ mắc các bệnh mãn tính. |
| 12 | 15 | -0.00696 | Vịnh Hạ Long ở Quảng Ninh có gần hai nghìn hòn đảo đá vôi với nhiều hang động đẹp. Nơi đây được UNESCO công nhận là di sản thiên nhiên thế giới và thu hút du khách bằng các chuyến du thuyền ngủ đêm trên vịnh. |
| 13 | 3 | -0.01025 | Systolic array là lưới các phần tử xử lý, mỗi phần tử nhân hai số INT8 rồi cộng dồn vào thanh ghi 32 bit. Dữ liệu chảy qua mảng theo nhịp clock nên phép nhân ma trận lớn được chia thành các tile và tận dụng tối đa DSP trên FPGA. |
| 14 | 17 | -0.01257 | Học sinh lớp mười hai đang tập trung ôn tập cho kỳ thi tốt nghiệp trung học phổ thông. Nhiều trường tổ chức thi thử, còn phụ huynh thì chuẩn bị bữa ăn đầy đủ dinh dưỡng để con có sức khỏe tốt trong mùa thi. |
| 15 | 7 | -0.01984 | Người nào có lỗi cố ý hoặc vô ý xâm phạm tính mạng, sức khỏe, danh dự, nhân phẩm, uy tín, tài sản hoặc quyền, lợi ích hợp pháp khác của người khác mà gây thiệt hại thì phải bồi thường. Thiệt hại được bồi thường toàn bộ và kịp thời, trừ trường hợp các bên có thỏa thuận khác. |
| 16 | 1 | -0.03506 | Đồ án dùng bo mạch Kria KV260 để tăng tốc mô hình nhúng câu MiniLM. Phần mềm trên ARM gửi token xuống phần cứng qua AXI, bộ tăng tốc tính toàn bộ 12 lớp encoder rồi trả về vector 384 chiều để so khớp với cơ sở dữ liệu văn bản. |
| 17 | 10 | -0.03683 | Giao dịch dân sự do người chưa thành niên xác lập, thực hiện mà theo quy định phải có người đại diện đồng ý nhưng lại không có sự đồng ý đó thì có thể bị Tòa án tuyên bố vô hiệu theo yêu cầu của người đại diện. Khi giao dịch vô hiệu, các bên phải hoàn trả cho nhau những gì đã nhận. |
| 18 | 4 | -0.04245 | Sau bước place-and-route, Vivado tạo báo cáo timing cho từng đường dữ liệu. Kỹ sư cần kiểm tra worst negative slack của setup, hold và pulse width; nếu slack âm thì phải thêm tầng pipeline hoặc tối ưu lại logic thay vì giảm tần số clock. |
| 19 | 14 | -0.05582 | Giá vàng trong nước tăng mạnh theo xu hướng của thị trường thế giới khi nhà đầu tư tìm đến kênh trú ẩn an toàn. Chênh lệch giữa giá mua và giá bán cũng bị nới rộng, khiến người mua ngắn hạn dễ chịu lỗ. |
| 20 | 5 | -0.08463 | Lượng tử hóa INT8 thay số thực 32 bit bằng số nguyên 8 bit kèm hệ số tỉ lệ. Cách này giảm bốn lần dung lượng trọng số, tiết kiệm băng thông bộ nhớ và cho phép mỗi khối DSP thực hiện nhiều phép nhân hơn, đổi lại một sai số nhỏ so với mô hình gốc. |
| 21 | 8 | -0.11069 | Thời hiệu khởi kiện để yêu cầu Tòa án giải quyết tranh chấp hợp đồng là ba năm, kể từ ngày người có quyền yêu cầu biết hoặc phải biết quyền và lợi ích hợp pháp của mình bị xâm phạm. Hết thời hiệu, người khởi kiện có thể mất quyền yêu cầu Tòa án bảo vệ. |

## 2. Sai số chi tiết

Error (%) = 100 · |NumPy − PyTorch| / max(max(PyTorch) − min(PyTorch), 1e-8); max/min lấy trên toàn bộ tensor (hoặc toàn bộ cột score) của PyTorch.

### 2.1. RAG score: cosine(query, passage)

| # | PyTorch | NumPy | Abs error | Error (%) | Hạng PT | Hạng NP | Passage |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| 1 | -0.02714 | -0.03506 | 0.00792 | 0.9381 | 16 | 16 | Đồ án dùng bo mạch Kria KV260 để tăng tốc mô hình nhúng câu MiniLM. Phần mềm trên ARM gửi token xuống phần cứng qua AXI, bộ tăng tốc tính toàn bộ 12 lớp encoder rồi trả về vector 384 chiều để so khớp với cơ sở dữ liệu văn bản. |
| 2 | 0.07633 | 0.07260 | 0.00373 | 0.4411 | 6 | 6 | Giao thức AXI4 tách kênh địa chỉ, dữ liệu và phản hồi, nên master có thể phát nhiều giao dịch outstanding mà không cần chờ giao dịch trước hoàn tất. Mỗi giao dịch mang một ID, và slave được phép trả kết quả không theo thứ tự giữa các ID khác nhau. |
| 3 | 0.00032 | -0.01025 | 0.01058 | 1.2522 | 12 | **13** | Systolic array là lưới các phần tử xử lý, mỗi phần tử nhân hai số INT8 rồi cộng dồn vào thanh ghi 32 bit. Dữ liệu chảy qua mảng theo nhịp clock nên phép nhân ma trận lớn được chia thành các tile và tận dụng tối đa DSP trên FPGA. |
| 4 | -0.03863 | -0.04245 | 0.00382 | 0.4524 | 18 | 18 | Sau bước place-and-route, Vivado tạo báo cáo timing cho từng đường dữ liệu. Kỹ sư cần kiểm tra worst negative slack của setup, hold và pulse width; nếu slack âm thì phải thêm tầng pipeline hoặc tối ưu lại logic thay vì giảm tần số clock. |
| 5 | -0.07790 | -0.08463 | 0.00672 | 0.7962 | 20 | 20 | Lượng tử hóa INT8 thay số thực 32 bit bằng số nguyên 8 bit kèm hệ số tỉ lệ. Cách này giảm bốn lần dung lượng trọng số, tiết kiệm băng thông bộ nhớ và cho phép mỗi khối DSP thực hiện nhiều phép nhân hơn, đổi lại một sai số nhỏ so với mô hình gốc. |
| 6 | 0.02393 | 0.01559 | 0.00833 | 0.9869 | 10 | 10 | Theo Bộ luật Dân sự, hợp đồng là sự thỏa thuận giữa các bên về việc xác lập, thay đổi hoặc chấm dứt quyền, nghĩa vụ dân sự. Hợp đồng có hiệu lực từ thời điểm giao kết, trừ khi các bên có thỏa thuận khác hoặc luật có quy định khác về thời điểm có hiệu lực. |
| 7 | -0.01112 | -0.01984 | 0.00872 | 1.0320 | 14 | **15** | Người nào có lỗi cố ý hoặc vô ý xâm phạm tính mạng, sức khỏe, danh dự, nhân phẩm, uy tín, tài sản hoặc quyền, lợi ích hợp pháp khác của người khác mà gây thiệt hại thì phải bồi thường. Thiệt hại được bồi thường toàn bộ và kịp thời, trừ trường hợp các bên có thỏa thuận khác. |
| 8 | -0.10562 | -0.11069 | 0.00507 | 0.6000 | 21 | 21 | Thời hiệu khởi kiện để yêu cầu Tòa án giải quyết tranh chấp hợp đồng là ba năm, kể từ ngày người có quyền yêu cầu biết hoặc phải biết quyền và lợi ích hợp pháp của mình bị xâm phạm. Hết thời hiệu, người khởi kiện có thể mất quyền yêu cầu Tòa án bảo vệ. |
| 9 | 0.04172 | 0.04114 | 0.00058 | 0.0692 | 7 | 7 | Di sản thừa kế được chia theo di chúc nếu người chết để lại di chúc hợp pháp. Khi không có di chúc hoặc di chúc không hợp pháp, di sản được chia theo pháp luật cho những người thừa kế cùng hàng, trong đó hàng thứ nhất gồm vợ, chồng, cha mẹ và con của người chết. |
| 10 | -0.03057 | -0.03683 | 0.00627 | 0.7421 | 17 | 17 | Giao dịch dân sự do người chưa thành niên xác lập, thực hiện mà theo quy định phải có người đại diện đồng ý nhưng lại không có sự đồng ý đó thì có thể bị Tòa án tuyên bố vô hiệu theo yêu cầu của người đại diện. Khi giao dịch vô hiệu, các bên phải hoàn trả cho nhau những gì đã nhận. |
| 11 | 0.09290 | 0.08655 | 0.00636 | 0.7525 | 5 | 5 | Hôm nay trời mưa từ sáng sớm nên tôi quyết định ở nhà đọc sách. Tôi pha một ấm trà nóng, ngồi cạnh cửa sổ nghe tiếng mưa rơi và đọc hết cuốn tiểu thuyết mà bạn tặng từ tháng trước. |
| 12 | 0.33803 | 0.33496 | 0.00307 | 0.3638 | 2 | 2 | Phở bò Hà Nội nổi tiếng với nước dùng trong, được ninh nhiều giờ từ xương bò cùng quế, hồi, thảo quả và gừng nướng. Bát phở ngon cần bánh phở mềm, thịt bò thái mỏng và thêm hành lá, rau thơm khi ăn. |
| 13 | 0.03259 | 0.03378 | 0.00119 | 0.1413 | 8 | 8 | Đội tuyển bóng đá Việt Nam giành chiến thắng trong trận chung kết sau khi ghi bàn quyết định ở những phút cuối. Hàng nghìn cổ động viên đổ ra đường ăn mừng, cờ đỏ sao vàng rợp khắp các tuyến phố trung tâm. |
| 14 | -0.05272 | -0.05582 | 0.00310 | 0.3666 | 19 | 19 | Giá vàng trong nước tăng mạnh theo xu hướng của thị trường thế giới khi nhà đầu tư tìm đến kênh trú ẩn an toàn. Chênh lệch giữa giá mua và giá bán cũng bị nới rộng, khiến người mua ngắn hạn dễ chịu lỗ. |
| 15 | -0.01039 | -0.00696 | 0.00343 | 0.4062 | 13 | **12** | Vịnh Hạ Long ở Quảng Ninh có gần hai nghìn hòn đảo đá vôi với nhiều hang động đẹp. Nơi đây được UNESCO công nhận là di sản thiên nhiên thế giới và thu hút du khách bằng các chuyến du thuyền ngủ đêm trên vịnh. |
| 16 | 0.01506 | 0.01108 | 0.00398 | 0.4715 | 11 | 11 | Để giữ sức khỏe, mỗi người nên uống đủ nước, ngủ từ bảy đến tám tiếng mỗi đêm và tập thể dục đều đặn. Chế độ ăn nhiều rau xanh, hạn chế đồ ngọt và đồ chiên rán cũng giúp giảm nguy cơ mắc các bệnh mãn tính. |
| 17 | -0.01181 | -0.01257 | 0.00076 | 0.0899 | 15 | **14** | Học sinh lớp mười hai đang tập trung ôn tập cho kỳ thi tốt nghiệp trung học phổ thông. Nhiều trường tổ chức thi thử, còn phụ huynh thì chuẩn bị bữa ăn đầy đủ dinh dưỡng để con có sức khỏe tốt trong mùa thi. |
| 18 | 0.17463 | 0.16965 | 0.00498 | 0.5895 | 3 | 3 | Mèo là loài vật ngủ rất nhiều, trung bình từ mười hai đến mười sáu tiếng mỗi ngày. Chúng thường hoạt động mạnh vào lúc sáng sớm và chiều tối, phần còn lại trong ngày dành để nghỉ ngơi và chải lông. |
| 19 | 0.02980 | 0.02771 | 0.00209 | 0.2479 | 9 | 9 | Thành phố Hồ Chí Minh thường xuyên bị ngập khi triều cường dâng cao kết hợp với mưa lớn. Nhiều tuyến đường biến thành sông, xe máy chết máy giữa đường và người dân phải chờ nước rút mới có thể đi tiếp. |
| 20 | 0.14595 | 0.14334 | 0.00261 | 0.3088 | 4 | 4 | Python là ngôn ngữ lập trình phổ biến trong học máy nhờ cú pháp dễ đọc và hệ sinh thái thư viện phong phú. Các thư viện như NumPy, PyTorch và scikit-learn giúp xây dựng, huấn luyện và đánh giá mô hình nhanh chóng. |
| 21 | 0.73892 | 0.73648 | 0.00244 | 0.2892 | 1 | 1 | Chó là động vật có vú được con người thuần hóa từ hàng nghìn năm trước. Chúng có khứu giác rất nhạy, trung thành với chủ và dễ huấn luyện, nên thường được nuôi để giữ nhà, chăn gia súc, tìm kiếm cứu nạn hoặc làm bạn đồng hành trong gia đình. |

### 2.2. Sentence embedding của từng text

Text #0 là query.

| # | Mean err (%) | Max err (%) | MAE | Max abs | Cosine | Text |
| ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| 0 | 0.4243 | 1.7815 | 0.0068717 | 0.028856 | 0.999493 | chó là động vật như thế nào? |
| 1 | 0.7329 | 3.6774 | 0.0072422 | 0.036338 | 0.998461 | Đồ án dùng bo mạch Kria KV260 để tăng tốc mô hình nhúng câu MiniLM. Phần mềm trên ARM gửi token xuống phần cứng qua AXI, bộ tăng tốc tính toàn bộ 12 lớp encoder rồi trả về vector 384 chiều để so khớp với cơ sở dữ liệu văn bản. |
| 2 | 0.6570 | 2.3388 | 0.0062544 | 0.022264 | 0.998909 | Giao thức AXI4 tách kênh địa chỉ, dữ liệu và phản hồi, nên master có thể phát nhiều giao dịch outstanding mà không cần chờ giao dịch trước hoàn tất. Mỗi giao dịch mang một ID, và slave được phép trả kết quả không theo thứ tự giữa các ID khác nhau. |
| 3 | 0.7390 | 2.8210 | 0.0067004 | 0.025579 | 0.998616 | Systolic array là lưới các phần tử xử lý, mỗi phần tử nhân hai số INT8 rồi cộng dồn vào thanh ghi 32 bit. Dữ liệu chảy qua mảng theo nhịp clock nên phép nhân ma trận lớn được chia thành các tile và tận dụng tối đa DSP trên FPGA. |
| 4 | 0.7767 | 2.7115 | 0.0073687 | 0.025725 | 0.998483 | Sau bước place-and-route, Vivado tạo báo cáo timing cho từng đường dữ liệu. Kỹ sư cần kiểm tra worst negative slack của setup, hold và pulse width; nếu slack âm thì phải thêm tầng pipeline hoặc tối ưu lại logic thay vì giảm tần số clock. |
| 5 | 0.6695 | 2.6041 | 0.00671 | 0.0261 | 0.998810 | Lượng tử hóa INT8 thay số thực 32 bit bằng số nguyên 8 bit kèm hệ số tỉ lệ. Cách này giảm bốn lần dung lượng trọng số, tiết kiệm băng thông bộ nhớ và cho phép mỗi khối DSP thực hiện nhiều phép nhân hơn, đổi lại một sai số nhỏ so với mô hình gốc. |
| 6 | 0.4298 | 1.5971 | 0.0054145 | 0.020121 | 0.999362 | Theo Bộ luật Dân sự, hợp đồng là sự thỏa thuận giữa các bên về việc xác lập, thay đổi hoặc chấm dứt quyền, nghĩa vụ dân sự. Hợp đồng có hiệu lực từ thời điểm giao kết, trừ khi các bên có thỏa thuận khác hoặc luật có quy định khác về thời điểm có hiệu lực. |
| 7 | 0.4331 | 1.6543 | 0.0054203 | 0.020703 | 0.999342 | Người nào có lỗi cố ý hoặc vô ý xâm phạm tính mạng, sức khỏe, danh dự, nhân phẩm, uy tín, tài sản hoặc quyền, lợi ích hợp pháp khác của người khác mà gây thiệt hại thì phải bồi thường. Thiệt hại được bồi thường toàn bộ và kịp thời, trừ trường hợp các bên có thỏa thuận khác. |
| 8 | 0.4831 | 1.9636 | 0.0054988 | 0.02235 | 0.999309 | Thời hiệu khởi kiện để yêu cầu Tòa án giải quyết tranh chấp hợp đồng là ba năm, kể từ ngày người có quyền yêu cầu biết hoặc phải biết quyền và lợi ích hợp pháp của mình bị xâm phạm. Hết thời hiệu, người khởi kiện có thể mất quyền yêu cầu Tòa án bảo vệ. |
| 9 | 0.4154 | 1.6777 | 0.0053287 | 0.021521 | 0.999443 | Di sản thừa kế được chia theo di chúc nếu người chết để lại di chúc hợp pháp. Khi không có di chúc hoặc di chúc không hợp pháp, di sản được chia theo pháp luật cho những người thừa kế cùng hàng, trong đó hàng thứ nhất gồm vợ, chồng, cha mẹ và con của người chết. |
| 10 | 0.5090 | 2.0171 | 0.0059384 | 0.023535 | 0.998937 | Giao dịch dân sự do người chưa thành niên xác lập, thực hiện mà theo quy định phải có người đại diện đồng ý nhưng lại không có sự đồng ý đó thì có thể bị Tòa án tuyên bố vô hiệu theo yêu cầu của người đại diện. Khi giao dịch vô hiệu, các bên phải hoàn trả cho nhau những gì đã nhận. |
| 11 | 0.4181 | 2.0433 | 0.0045002 | 0.021993 | 0.999630 | Hôm nay trời mưa từ sáng sớm nên tôi quyết định ở nhà đọc sách. Tôi pha một ấm trà nóng, ngồi cạnh cửa sổ nghe tiếng mưa rơi và đọc hết cuốn tiểu thuyết mà bạn tặng từ tháng trước. |
| 12 | 0.6114 | 3.1280 | 0.0057418 | 0.029374 | 0.999020 | Phở bò Hà Nội nổi tiếng với nước dùng trong, được ninh nhiều giờ từ xương bò cùng quế, hồi, thảo quả và gừng nướng. Bát phở ngon cần bánh phở mềm, thịt bò thái mỏng và thêm hành lá, rau thơm khi ăn. |
| 13 | 0.4355 | 1.7496 | 0.005335 | 0.021433 | 0.999550 | Đội tuyển bóng đá Việt Nam giành chiến thắng trong trận chung kết sau khi ghi bàn quyết định ở những phút cuối. Hàng nghìn cổ động viên đổ ra đường ăn mừng, cờ đỏ sao vàng rợp khắp các tuyến phố trung tâm. |
| 14 | 0.4719 | 1.5850 | 0.0051531 | 0.017308 | 0.999360 | Giá vàng trong nước tăng mạnh theo xu hướng của thị trường thế giới khi nhà đầu tư tìm đến kênh trú ẩn an toàn. Chênh lệch giữa giá mua và giá bán cũng bị nới rộng, khiến người mua ngắn hạn dễ chịu lỗ. |
| 15 | 0.4279 | 1.7048 | 0.0048193 | 0.019202 | 0.999413 | Vịnh Hạ Long ở Quảng Ninh có gần hai nghìn hòn đảo đá vôi với nhiều hang động đẹp. Nơi đây được UNESCO công nhận là di sản thiên nhiên thế giới và thu hút du khách bằng các chuyến du thuyền ngủ đêm trên vịnh. |
| 16 | 0.5404 | 2.4721 | 0.0051718 | 0.02366 | 0.999501 | Để giữ sức khỏe, mỗi người nên uống đủ nước, ngủ từ bảy đến tám tiếng mỗi đêm và tập thể dục đều đặn. Chế độ ăn nhiều rau xanh, hạn chế đồ ngọt và đồ chiên rán cũng giúp giảm nguy cơ mắc các bệnh mãn tính. |
| 17 | 0.3615 | 1.3110 | 0.0039405 | 0.014291 | 0.999602 | Học sinh lớp mười hai đang tập trung ôn tập cho kỳ thi tốt nghiệp trung học phổ thông. Nhiều trường tổ chức thi thử, còn phụ huynh thì chuẩn bị bữa ăn đầy đủ dinh dưỡng để con có sức khỏe tốt trong mùa thi. |
| 18 | 0.3340 | 1.8313 | 0.0037504 | 0.020563 | 0.999662 | Mèo là loài vật ngủ rất nhiều, trung bình từ mười hai đến mười sáu tiếng mỗi ngày. Chúng thường hoạt động mạnh vào lúc sáng sớm và chiều tối, phần còn lại trong ngày dành để nghỉ ngơi và chải lông. |
| 19 | 0.4669 | 1.9379 | 0.0050221 | 0.020844 | 0.999485 | Thành phố Hồ Chí Minh thường xuyên bị ngập khi triều cường dâng cao kết hợp với mưa lớn. Nhiều tuyến đường biến thành sông, xe máy chết máy giữa đường và người dân phải chờ nước rút mới có thể đi tiếp. |
| 20 | 0.4894 | 1.8939 | 0.0060672 | 0.023479 | 0.999196 | Python là ngôn ngữ lập trình phổ biến trong học máy nhờ cú pháp dễ đọc và hệ sinh thái thư viện phong phú. Các thư viện như NumPy, PyTorch và scikit-learn giúp xây dựng, huấn luyện và đánh giá mô hình nhanh chóng. |
| 21 | 0.4771 | 1.6813 | 0.0045683 | 0.0161 | 0.999471 | Chó là động vật có vú được con người thuần hóa từ hàng nghìn năm trước. Chúng có khứu giác rất nhạy, trung thành với chủ và dễ huấn luyện, nên thường được nuôi để giữ nhà, chăn gia súc, tìm kiếm cứu nạn hoặc làm bạn đồng hành trong gia đình. |

8 giá trị đầu của embedding query:

|  | [0] | [1] | [2] | [3] | [4] | [5] | [6] | [7] |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| PyTorch | 0.17548 | -0.17797 | -0.20441 | 0.38143 | -0.38627 | -0.44925 | 0.00974 | -0.04302 |
| NumPy | 0.17302 | -0.19377 | -0.20132 | 0.39325 | -0.37349 | -0.44527 | 0.00810 | -0.05522 |

### 2.3. Sai số theo layer (query)

Tóm tắt output của từng khối:

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `embeddings.output` | (1, 10, 384) | 0.0646 | 0.3634 | 0.0093564 | 0.052663 | 0.999837 |
| `encoder.layer.0.output` | (1, 10, 384) | 0.0648 | 0.3945 | 0.0094066 | 0.057247 | 0.999829 |
| `encoder.layer.1.output` | (1, 10, 384) | 0.0860 | 0.6627 | 0.012058 | 0.092888 | 0.999736 |
| `encoder.layer.2.output` | (1, 10, 384) | 0.1068 | 0.6051 | 0.0151 | 0.085569 | 0.999622 |
| `encoder.layer.3.output` | (1, 10, 384) | 0.1360 | 0.8321 | 0.018095 | 0.11069 | 0.999515 |
| `encoder.layer.4.output` | (1, 10, 384) | 0.2120 | 1.0929 | 0.020833 | 0.10738 | 0.999397 |
| `encoder.layer.5.output` | (1, 10, 384) | 0.1865 | 0.9683 | 0.01948 | 0.10116 | 0.999405 |
| `encoder.layer.6.output` | (1, 10, 384) | 0.1816 | 1.1268 | 0.020423 | 0.12671 | 0.999378 |
| `encoder.layer.7.output` | (1, 10, 384) | 0.1737 | 1.3601 | 0.019823 | 0.15523 | 0.999370 |
| `encoder.layer.8.output` | (1, 10, 384) | 0.1765 | 1.9995 | 0.018774 | 0.21266 | 0.999373 |
| `encoder.layer.9.output` | (1, 10, 384) | 0.1604 | 1.8675 | 0.016311 | 0.18986 | 0.999369 |
| `encoder.layer.10.output` | (1, 10, 384) | 0.1290 | 1.2329 | 0.015518 | 0.14832 | 0.999447 |
| `encoder.layer.11.output` | (1, 10, 384) | 0.3254 | 2.1210 | 0.010694 | 0.069706 | 0.999056 |
| `pooling.output` | (1, 384) | 0.4243 | 1.7815 | 0.0068717 | 0.028856 | 0.999493 |

#### `embeddings`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `word` | (1, 10, 384) | 0.0380 | 0.2804 | 0.0003514 | 0.0025927 | 0.999807 |
| `position` | (1, 10, 384) | 0.0197 | 0.2683 | 0.0001962 | 0.0026785 | 0.999519 |
| `token_type` | (1, 10, 384) | 0.1134 | 0.2220 | 6.9599e-05 | 0.00013621 | 0.999956 |
| `sum` | (1, 10, 384) | 0.0283 | 0.2237 | 0.00046135 | 0.0036424 | 0.999744 |
| `output` | (1, 10, 384) | 0.0646 | 0.3634 | 0.0093564 | 0.052663 | 0.999837 |

#### `encoder.layer.0`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.1569 | 1.4082 | 0.011888 | 0.10668 | 0.999801 |
| `attention.self.key.output` | (1, 10, 384) | 0.1596 | 1.5560 | 0.01229 | 0.11983 | 0.999837 |
| `attention.self.value.output` | (1, 10, 384) | 0.1278 | 1.1975 | 0.0062026 | 0.058126 | 0.999817 |
| `attention.self.output` | (1, 10, 384) | 0.2131 | 2.1815 | 0.0051874 | 0.053114 | 0.999431 |
| `attention.output.dense.output` | (1, 10, 384) | 0.2540 | 1.7281 | 0.0045053 | 0.030652 | 0.999405 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0318 | 0.2378 | 0.014045 | 0.10503 | 0.999807 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.0483 | 0.6313 | 0.020246 | 0.26453 | 0.999881 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.0093 | 0.4922 | 0.00292 | 0.15497 | 0.999741 |
| `output.dense.output` | (1, 10, 384) | 0.0120 | 0.3245 | 0.01668 | 0.45142 | 0.999861 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.0648 | 0.3945 | 0.0094066 | 0.057247 | 0.999829 |
| `output` | (1, 10, 384) | 0.0648 | 0.3945 | 0.0094066 | 0.057247 | 0.999829 |

#### `encoder.layer.1`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.1558 | 1.4474 | 0.014158 | 0.13155 | 0.999837 |
| `attention.self.key.output` | (1, 10, 384) | 0.1691 | 1.4585 | 0.014806 | 0.12772 | 0.999830 |
| `attention.self.value.output` | (1, 10, 384) | 0.1285 | 1.0277 | 0.0077337 | 0.061831 | 0.999793 |
| `attention.self.output` | (1, 10, 384) | 0.2083 | 1.6962 | 0.0079151 | 0.064445 | 0.999118 |
| `attention.output.dense.output` | (1, 10, 384) | 0.3289 | 1.8595 | 0.0067898 | 0.038385 | 0.998974 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0252 | 0.1958 | 0.015605 | 0.12104 | 0.999842 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.0697 | 1.1048 | 0.025566 | 0.40511 | 0.999745 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.0175 | 0.8321 | 0.004208 | 0.19964 | 0.999284 |
| `output.dense.output` | (1, 10, 384) | 0.0173 | 1.0086 | 0.016752 | 0.97932 | 0.999842 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.0860 | 0.6627 | 0.012058 | 0.092888 | 0.999736 |
| `output` | (1, 10, 384) | 0.0860 | 0.6627 | 0.012058 | 0.092888 | 0.999736 |

#### `encoder.layer.2`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.1798 | 1.3812 | 0.016543 | 0.12706 | 0.999825 |
| `attention.self.key.output` | (1, 10, 384) | 0.2050 | 1.1820 | 0.01635 | 0.094285 | 0.999777 |
| `attention.self.value.output` | (1, 10, 384) | 0.2262 | 1.3248 | 0.010752 | 0.062963 | 0.999681 |
| `attention.self.output` | (1, 10, 384) | 0.3167 | 2.1439 | 0.0097227 | 0.065808 | 0.998297 |
| `attention.output.dense.output` | (1, 10, 384) | 0.4345 | 3.4006 | 0.0080803 | 0.063243 | 0.998191 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0316 | 0.2427 | 0.017956 | 0.138 | 0.999783 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.0884 | 0.9530 | 0.026662 | 0.28736 | 0.999767 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.0222 | 0.6871 | 0.004659 | 0.14423 | 0.999351 |
| `output.dense.output` | (1, 10, 384) | 0.0275 | 0.3216 | 0.018138 | 0.21238 | 0.999666 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.1068 | 0.6051 | 0.0151 | 0.085569 | 0.999622 |
| `output` | (1, 10, 384) | 0.1068 | 0.6051 | 0.0151 | 0.085569 | 0.999622 |

#### `encoder.layer.3`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.2167 | 1.5577 | 0.018432 | 0.13248 | 0.999781 |
| `attention.self.key.output` | (1, 10, 384) | 0.2343 | 1.3844 | 0.018383 | 0.10863 | 0.999729 |
| `attention.self.value.output` | (1, 10, 384) | 0.2863 | 1.4320 | 0.014764 | 0.073854 | 0.999531 |
| `attention.self.output` | (1, 10, 384) | 0.3158 | 1.8500 | 0.011699 | 0.068539 | 0.998538 |
| `attention.output.dense.output` | (1, 10, 384) | 0.4615 | 2.8006 | 0.010888 | 0.066081 | 0.998255 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0360 | 0.2201 | 0.021342 | 0.13039 | 0.999715 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.1233 | 1.5926 | 0.030733 | 0.39698 | 0.999676 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.0360 | 1.5099 | 0.0055963 | 0.23452 | 0.999022 |
| `output.dense.output` | (1, 10, 384) | 0.0496 | 0.5828 | 0.020403 | 0.23976 | 0.999114 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.1360 | 0.8321 | 0.018095 | 0.11069 | 0.999515 |
| `output` | (1, 10, 384) | 0.1360 | 0.8321 | 0.018095 | 0.11069 | 0.999515 |

#### `encoder.layer.4`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.2331 | 1.1695 | 0.022245 | 0.11162 | 0.999708 |
| `attention.self.key.output` | (1, 10, 384) | 0.2403 | 1.2551 | 0.021945 | 0.11461 | 0.999633 |
| `attention.self.value.output` | (1, 10, 384) | 0.2861 | 1.3205 | 0.018434 | 0.085095 | 0.999495 |
| `attention.self.output` | (1, 10, 384) | 0.3086 | 1.8013 | 0.01575 | 0.09194 | 0.998445 |
| `attention.output.dense.output` | (1, 10, 384) | 0.5148 | 2.5974 | 0.014628 | 0.073802 | 0.998146 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0501 | 0.5389 | 0.022742 | 0.24438 | 0.999564 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.0727 | 0.9503 | 0.033402 | 0.43689 | 0.999654 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.0188 | 1.1291 | 0.006668 | 0.40025 | 0.999496 |
| `output.dense.output` | (1, 10, 384) | 0.0301 | 0.9852 | 0.041995 | 1.3739 | 0.999487 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.2120 | 1.0929 | 0.020833 | 0.10738 | 0.999397 |
| `output` | (1, 10, 384) | 0.2120 | 1.0929 | 0.020833 | 0.10738 | 0.999397 |

#### `encoder.layer.5`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.2799 | 1.6091 | 0.025073 | 0.14412 | 0.999653 |
| `attention.self.key.output` | (1, 10, 384) | 0.2951 | 1.4727 | 0.02528 | 0.12615 | 0.999580 |
| `attention.self.value.output` | (1, 10, 384) | 0.3022 | 1.4151 | 0.021088 | 0.098738 | 0.999429 |
| `attention.self.output` | (1, 10, 384) | 0.3932 | 2.3660 | 0.016886 | 0.10162 | 0.998147 |
| `attention.output.dense.output` | (1, 10, 384) | 0.5235 | 3.1136 | 0.015902 | 0.09459 | 0.997834 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0642 | 0.6791 | 0.029734 | 0.31438 | 0.999364 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.0823 | 1.3600 | 0.049925 | 0.82538 | 0.999292 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.0162 | 1.5935 | 0.0073736 | 0.72391 | 0.999595 |
| `output.dense.output` | (1, 10, 384) | 0.0177 | 0.9583 | 0.036161 | 1.9551 | 0.999835 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.1865 | 0.9683 | 0.01948 | 0.10116 | 0.999405 |
| `output` | (1, 10, 384) | 0.1865 | 0.9683 | 0.01948 | 0.10116 | 0.999405 |

#### `encoder.layer.6`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.3185 | 1.6551 | 0.023745 | 0.12339 | 0.999655 |
| `attention.self.key.output` | (1, 10, 384) | 0.3079 | 2.2282 | 0.024934 | 0.18043 | 0.999544 |
| `attention.self.value.output` | (1, 10, 384) | 0.3266 | 1.6320 | 0.020871 | 0.1043 | 0.999399 |
| `attention.self.output` | (1, 10, 384) | 0.3475 | 2.6622 | 0.013242 | 0.10144 | 0.998641 |
| `attention.output.dense.output` | (1, 10, 384) | 0.4399 | 2.4149 | 0.012259 | 0.067297 | 0.998462 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0408 | 0.3048 | 0.023729 | 0.17739 | 0.999778 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.0678 | 0.8720 | 0.038431 | 0.49457 | 0.999509 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.0258 | 1.3308 | 0.0066675 | 0.34401 | 0.999446 |
| `output.dense.output` | (1, 10, 384) | 0.0252 | 1.4364 | 0.029497 | 1.6801 | 0.999854 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.1816 | 1.1268 | 0.020423 | 0.12671 | 0.999378 |
| `output` | (1, 10, 384) | 0.1816 | 1.1268 | 0.020423 | 0.12671 | 0.999378 |

#### `encoder.layer.7`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.3066 | 1.4609 | 0.024517 | 0.11681 | 0.999630 |
| `attention.self.key.output` | (1, 10, 384) | 0.3264 | 1.4891 | 0.024096 | 0.10994 | 0.999540 |
| `attention.self.value.output` | (1, 10, 384) | 0.2875 | 1.4472 | 0.020823 | 0.10481 | 0.999370 |
| `attention.self.output` | (1, 10, 384) | 0.3719 | 2.4697 | 0.013263 | 0.088079 | 0.998347 |
| `attention.output.dense.output` | (1, 10, 384) | 0.5217 | 3.4687 | 0.012274 | 0.081609 | 0.998126 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0463 | 0.4867 | 0.023168 | 0.24352 | 0.999750 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.0735 | 0.9938 | 0.036281 | 0.49075 | 0.999521 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.0341 | 2.3569 | 0.0071014 | 0.49075 | 0.999103 |
| `output.dense.output` | (1, 10, 384) | 0.0283 | 1.7810 | 0.025605 | 1.6091 | 0.999784 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.1737 | 1.3601 | 0.019823 | 0.15523 | 0.999370 |
| `output` | (1, 10, 384) | 0.1737 | 1.3601 | 0.019823 | 0.15523 | 0.999370 |

#### `encoder.layer.8`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.3134 | 1.7057 | 0.023419 | 0.12745 | 0.999653 |
| `attention.self.key.output` | (1, 10, 384) | 0.3423 | 1.6078 | 0.023791 | 0.11176 | 0.999500 |
| `attention.self.value.output` | (1, 10, 384) | 0.3902 | 2.0493 | 0.020181 | 0.10598 | 0.999261 |
| `attention.self.output` | (1, 10, 384) | 0.4731 | 2.7462 | 0.01225 | 0.071102 | 0.997074 |
| `attention.output.dense.output` | (1, 10, 384) | 0.6039 | 2.9388 | 0.01031 | 0.050172 | 0.996897 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0333 | 0.6378 | 0.022881 | 0.43778 | 0.999841 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.1333 | 2.7661 | 0.042503 | 0.88175 | 0.999119 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.1229 | 6.3646 | 0.0077237 | 0.39997 | 0.998025 |
| `output.dense.output` | (1, 10, 384) | 0.1359 | 5.3805 | 0.02191 | 0.86721 | 0.996818 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.1765 | 1.9995 | 0.018774 | 0.21266 | 0.999373 |
| `output` | (1, 10, 384) | 0.1765 | 1.9995 | 0.018774 | 0.21266 | 0.999373 |

#### `encoder.layer.9`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.3609 | 1.7996 | 0.02215 | 0.11046 | 0.999584 |
| `attention.self.key.output` | (1, 10, 384) | 0.3639 | 1.7375 | 0.024063 | 0.1149 | 0.999477 |
| `attention.self.value.output` | (1, 10, 384) | 0.2891 | 1.5550 | 0.018004 | 0.096847 | 0.999321 |
| `attention.self.output` | (1, 10, 384) | 0.3616 | 2.8748 | 0.011951 | 0.095004 | 0.998661 |
| `attention.output.dense.output` | (1, 10, 384) | 0.5044 | 2.2783 | 0.0098792 | 0.04462 | 0.998325 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0398 | 1.1305 | 0.022662 | 0.64361 | 0.999756 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.1888 | 2.4920 | 0.038093 | 0.50283 | 0.999021 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.2084 | 7.2508 | 0.0087818 | 0.30556 | 0.997851 |
| `output.dense.output` | (1, 10, 384) | 0.7972 | 13.8685 | 0.019388 | 0.33726 | 0.994504 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.1604 | 1.8675 | 0.016311 | 0.18986 | 0.999369 |
| `output` | (1, 10, 384) | 0.1604 | 1.8675 | 0.016311 | 0.18986 | 0.999369 |

#### `encoder.layer.10`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.2692 | 1.3855 | 0.018389 | 0.094645 | 0.999574 |
| `attention.self.key.output` | (1, 10, 384) | 0.2818 | 1.8889 | 0.019013 | 0.12742 | 0.999488 |
| `attention.self.value.output` | (1, 10, 384) | 0.3187 | 1.7303 | 0.013985 | 0.075924 | 0.998985 |
| `attention.self.output` | (1, 10, 384) | 0.4018 | 2.6351 | 0.0086666 | 0.056844 | 0.998834 |
| `attention.output.dense.output` | (1, 10, 384) | 0.4773 | 2.7937 | 0.0062253 | 0.036434 | 0.998783 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0400 | 1.3696 | 0.020996 | 0.71859 | 0.999723 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.3924 | 4.4634 | 0.029991 | 0.3411 | 0.998801 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.2379 | 5.6104 | 0.0081096 | 0.19124 | 0.997967 |
| `output.dense.output` | (1, 10, 384) | 0.7527 | 5.1422 | 0.014379 | 0.098236 | 0.994073 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.1290 | 1.2329 | 0.015518 | 0.14832 | 0.999447 |
| `output` | (1, 10, 384) | 0.1290 | 1.2329 | 0.015518 | 0.14832 | 0.999447 |

#### `encoder.layer.11`

| Layer | Shape | Mean err (%) | Max err (%) | MAE | Max abs | Cosine |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| `attention.self.query.output` | (1, 10, 384) | 0.2633 | 1.2928 | 0.016692 | 0.081966 | 0.999761 |
| `attention.self.key.output` | (1, 10, 384) | 0.2964 | 1.7221 | 0.017229 | 0.1001 | 0.999611 |
| `attention.self.value.output` | (1, 10, 384) | 0.2924 | 1.5610 | 0.012215 | 0.06522 | 0.999228 |
| `attention.self.output` | (1, 10, 384) | 0.2850 | 2.2726 | 0.0098166 | 0.078268 | 0.999071 |
| `attention.output.dense.output` | (1, 10, 384) | 0.3152 | 4.2044 | 0.0071024 | 0.09474 | 0.998836 |
| `attention.output.LayerNorm.output` | (1, 10, 384) | 0.0769 | 1.8180 | 0.016875 | 0.39914 | 0.999550 |
| `intermediate.dense.output` | (1, 10, 1536) | 0.4122 | 2.3287 | 0.020399 | 0.11524 | 0.998569 |
| `intermediate.gelu.output` | (1, 10, 1536) | 0.3956 | 4.4540 | 0.008455 | 0.0952 | 0.998111 |
| `output.dense.output` | (1, 10, 384) | 0.7307 | 3.4369 | 0.010786 | 0.050734 | 0.995837 |
| `output.LayerNorm.output` | (1, 10, 384) | 0.3254 | 2.1210 | 0.010694 | 0.069706 | 0.999056 |
| `output` | (1, 10, 384) | 0.3254 | 2.1210 | 0.010694 | 0.069706 | 0.999056 |
