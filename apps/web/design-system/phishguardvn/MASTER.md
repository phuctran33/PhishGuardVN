# PhishGuard VN · Hệ giao diện Flutter Web

## Workspace v3

Điều hướng cấp sản phẩm dành một mục cho thao tác kiểm tra và bốn mục cho
tra cứu, học, cài tiện ích và đọc nghiên cứu. Form dùng nhãn ngắn và một hành
động chính. Bảng kết quả phân lớp theo tác vụ. Bằng chứng ưu tiên xuất hiện
đầu nhóm thương hiệu; nguồn, rule và phiên bản mở theo yêu cầu. Batch và
so sánh dùng cùng token với form chính. Cặp đối chiếu xếp chồng khi cột hẹp,
và trạng thái khác nhau luôn có văn bản.

Tab có nhãn, trạng thái chọn và thứ tự focus. Hộp thoại báo cáo có tên cho
công nghệ hỗ trợ. Trình chiếu tăng kích thước chữ. Riêng tư che hostname
cùng các phần chứa dữ liệu của người dùng khi xem hoặc xuất báo cáo.
[WAI Tabs](https://www.w3.org/WAI/ARIA/apg/patterns/tabs/) ·
[Carbon Data Table](https://carbondesignsystem.com/components/data-table/usage/) ·
[Báo cáo nghiệm thu](../../../../reports/brand_inspection_v3.md).

## Hướng thiết kế

Bản trước dùng nền navy, card kính và ảnh khiên tĩnh làm điểm nhìn. Trong ảnh
kiểm thử desktop, người dùng đọc điểm, ngưỡng và model trước khi thấy các
công cụ bổ sung. Người dùng mới cần một kết luận ngắn và bước tiếp theo,
còn người hướng dẫn cần tới được phần kỹ thuật ngay khi muốn.

Bản hiện tại dùng một vùng quét trên nền sáng ấm và bảng màu petrol ở chế độ
tối. Một nút chính xử lý URL. Kết luận và hành động xuất hiện trước,
**Chi tiết kỹ thuật** mở nhãn, model, điểm và ngưỡng. Hai công cụ độc lập đọc
cấu trúc URL và tra cứu ca lịch sử. Giao diện mặc định theo hệ thống.
Các ca mẫu mở đúng công cụ và nói rõ bước nào gửi URL tới API.

UI UX Pro Max 2.15.0 đề xuất bố cục một cột, vai trò ngữ nghĩa cho màu và
điều hướng có focus. Frontend Design hướng dẫn cách dùng typography,
khoảng trắng và vector riêng cho nhận diện. Playwright/Chromium chạy nền
với bản build release, chụp ảnh và kiểm các luồng dùng API thật.

```sh
python3 ~/.agents/skills/ui-ux-pro-max/scripts/search.py 'cybersecurity URL checker public trust educational tool accessibility subtle geometric mascot' --design-system -p 'PhishGuard VN'
python3 ~/.agents/skills/ui-ux-pro-max/scripts/search.py 'responsive theme accessibility' --stack flutter
python3 ~/.agents/skills/ui-ux-pro-max/scripts/search.py 'feedback focus modal' --domain ux
```

- Phản hồi theo trạng thái thật, ưu tiên nhận biết thao tác, lỗi có đường phục hồi. [NN/g · Ten Usability Heuristics](https://www.nngroup.com/articles/ten-usability-heuristics/), [Carbon · Loading](https://carbondesignsystem.com/components/loading/usage/).
- Chọn cặp màu cho nội dung, nền, cảnh báo và điều khiển. Đo tương phản, kích thước mục tiêu, reflow, focus và live region. [Material 3 · Color roles](https://m3.material.io/styles/color/roles), [WCAG 2.2](https://www.w3.org/TR/WCAG22/).
- Đặt cảnh báo có chỉ dẫn hành động, giải thích kết quả và gắn với nguồn bằng chứng. [Google Safe Browsing](https://safebrowsing.google.com/).

## Vai trò màu

Nguồn token và theme là [guard_theme.dart](../../lib/guard_theme.dart).
Mỗi trạng thái quan trọng có icon và nội dung bằng chữ. Ảnh khiên phản ánh
trạng thái hiện tại và nằm ngoài cây ngữ nghĩa.

| Vai trò | Sáng | Tối |
|---|---|---|
| Canvas | `#F1F6F3` | `#102025` |
| Card | `#FFFFFF` | `#182D32` |
| Vùng hỗ trợ | `#E7F0EB` | `#213B3F` |
| Chữ | `#102A2A` | `#ECF6F1` |
| Chữ phụ | `#49615A` | `#B1C5BE` |
| Thao tác chính | `#126257` | `#ACE7CA` |
| Viền điều khiển | `#6B8278` | `#72968E` |
| Có dấu hiệu / lỗi | `#8A2D42` trên `#FDEBF0` | `#FFB1BA` trên `#452C37` |
| Cần chú ý | `#785018` trên `#FBF0DC` | `#F0CD94` trên `#453923` |

## Typography, bố cục và chuyển động

Be Vietnam Pro Bold dùng cho wordmark và tiêu đề ở 30–51 logical px.
Font lấy từ [Google Fonts](https://github.com/google/fonts/tree/beb9d301cb48781efa4443109be639bd0615ab8c/ofl/bevietnampro),
subset Latin/Vietnamese, kèm [SIL OFL](../../assets/fonts/BeVietnamPro-OFL.txt).
Roboto phục vụ nội dung và điều khiển, giữ asset local.
Vùng nội dung rộng tối đa 1136 logical px, gutter 14 hoặc 32 px.
Tiêu đề desktop ngắt theo cụm từ. Khi ngang hẹp, giữ logo gọn và đặt vùng
quét ngay sau tiêu đề. Text dài wrap và phần URL X-Ray có chỗ đọc đầy đủ
khi được chọn.

Nút có vùng chạm, focus ring và nhãn. Hộp thoại có nút đóng, Escape và vùng
cuộn riêng. Các panel mở rộng trong dòng đọc. Previews ảnh đối chiếu nằm
cạnh bằng chứng khi đủ rộng và xếp dọc trên mobile. Mỗi địa chỉ trích xuất
cần thao tác xác nhận trước khi gửi.

Khiên [vẽ bằng Flutter CustomPainter](../../lib/scan_shield.dart), với đường
quét chạy khi POST thật đang chờ. Nền minh họa nằm trên lớp tĩnh. Trên desktop,
đường quét truyền đạt trạng thái chờ. Bố cục hẹp dùng chỉ báo trên nút quét.
Kết quả xuất hiện khi response về. Các
transition ngắn dừng khi reduced motion được bật và khi widget bị hủy.
Nhãn benign đi với lời nhắc xác minh nguồn gửi.

## Kiểm chứng

Kiểm hai theme, chiều rộng 320–2560 px, desktop và landscape touch, chữ
200%, reduced motion, focus/keyboard, feedback và luồng ảnh.
Routine kiểm tương phản tối thiểu 4,5:1 cho chữ thường và 3:1 cho viền điều
khiển. Báo cáo phát hành ghi rõ ca chạy với API thật và ca chèn lỗi có kiểm
soát. [Biên bản Web](../../../../reports/week8_9_hung_verification.md).
