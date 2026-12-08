# PhishGuard VN · Brand Detector v3 và nghiệm thu Web

## A. Brand Detector

`brand-inspection-v3.0.0` đọc đầu ra parser phát hành và dựng các vùng hostname,
site/tenant, subdomain, từng path segment, từng tên hoặc giá trị query. Rule
ưu tiên domain tham chiếu và alias theo ranh giới token. Bằng chứng mismatch
đối chiếu từng thương hiệu với tập domain của chính brand đó. Path và query
chỉ tạo bằng chứng nhắc tên hoặc mơ hồ. Nguồn `support.google.com/youtube/`
được gắn cho quan hệ hỗ trợ, với phạm vi hostname đã xác minh.

| Phạm vi | V2 đã kiểm | V3 |
|---|---:|---:|
| Thương hiệu / domain có dữ liệu tham chiếu | 1.976 / 1.988 | 1.976 / 1.988 |
| Thương hiệu có alias | 225. Gồm 45 v1 và 180 bổ sung | 245 |
| Tên chuẩn hóa dùng cho alias | 247 dạng đã công bố, kể cả v1 | 283 khóa phân biệt |
| Phạm vi typo/homoglyph | Reference v1 với 45 thương hiệu | 221 thương hiệu, 238 khóa đủ điều kiện |
| Ngành / phạm vi Việt Nam | 35 / 3 | 35 / 3 |

45 thương hiệu tham chiếu gốc và 1.931 mục mở rộng tiếp tục cung cấp đối chiếu
exact. V2 có 1.751 mục mở rộng chưa khai báo alias. Overlay thêm 56 dòng có
nguồn cho 42 thương hiệu. Một số dòng là dạng tương đương sau chuẩn hóa hoặc
thêm điều kiện để tên ngắn dễ trùng nghĩa chỉ khớp trong ngữ cảnh. Phạm vi
near-match phụ thuộc alias cụ thể và ngân sách edit distance.
[Manifest](../src/phishguard_vn/resources/brand_catalog_v3.manifest.json) ·
[Overlay](../src/phishguard_vn/resources/brand_aliases_v3.csv).

Audit mã v1/v2 xác nhận miễn mismatch toàn cục của feature v1, giới hạn
near-match trên v1, trùng nghĩa `tiki`, các alias đã chọn còn sót tên có dấu,
và mơ hồ khi ghép token qua ranh giới URL. Nhóm H088/H091 kiểm tên phổ thông,
H113–H117 kiểm ngữ cảnh và H118 kiểm host trên hạ tầng chia sẻ. V3 giữ quyết
định của từng brand, tách vùng trước khi decode, lọc các từ mơ hồ, ngừng ở giới
hạn token và gộp kết quả theo brand, loại bằng chứng, vùng và rule.
[Fixture và nhãn](../tests/fixtures/brand_inspection_v3_holdout.json) ·
[Regression theo rule](../tests/test_brand_inspection_v3.py).

V3 dùng chỉ mục từ xóa để chọn ứng viên và Optimal String Alignment cho
chèn, xóa, thay và hoán vị liền kề. Bảng `confusables` và `Scripts` Unicode
16.0.0 được đóng gói cùng checksum để tính skeleton và ghi hệ chữ. Với
`github.io`, `blogspot.com`, `vercel.app` và `netlify.app`, site được đọc theo
private PSL đóng gói của tldextract. Chỉ mục được dựng lười trong một tiến
trình và tra offline. Evidence giới hạn 16 nhóm × 5 mục; response v3 chỉ trả
cờ hiện diện cho path/query/userinfo/fragment.
[Unicode UTS #39](https://www.unicode.org/reports/tr39/) ·
[Bảng ký tự Unicode 16](https://www.unicode.org/Public/security/16.0.0/) ·
[Public Suffix List](https://publicsuffix.org/list/).

### Đánh giá 132 ca giữ riêng

Fixture tổng hợp có nhãn theo cặp `(thương hiệu, loại bằng chứng)` và dự đoán
validation. Fixture dùng tên miền tham chiếu công khai và miền tài liệu, có
nhóm lỗi gõ, Unicode, ranh giới token, tenant và hard negative. Nhãn được đặt
trước lúc chạy benchmark và giữ nguyên khi rà ca lệch. Đây là phép đo QA
nội bộ, chưa có nhãn độc lập từ corpus triển khai.

| Chỉ số | Reference v1 | Inspection v2 | Inspection v3 |
|---|---:|---:|---:|
| Đúng toàn bộ bằng chứng | 55/132 | 110/132 | 131/132 |
| TP / FP / FN theo cặp danh tính | 24 / 6 / 73 | 83 / 7 / 14 | 97 / 0 / 0 |
| Precision / Recall / F1 theo danh tính (%) | 80,00 / 24,74 / 37,80 | 92,22 / 85,57 / 88,77 | 100 / 100 / 100 |
| Typo đúng cấp bằng chứng | 4/13 | 4/13 | 13/13 |
| Skeleton đúng cấp bằng chứng | 0/2 | 0/2 | 1/2 |
| Hard negative bị gắn thương hiệu | 6/24 | 6/24 | 0/24 |
| Latency p50 / p95 / p99 (ms) | 0,096 / 0,113 / 0,169 | 0,122 / 0,146 / 0,197 | 0,045 / 0,098 / 0,128 |

H127 nhận diện PayPal đúng ID, nhưng trả `hostname_brand_mismatch` thay cho
`possible_lookalike` do IDNA/UTS #46 chuẩn hóa ký tự La Mã tương thích về
ASCII trước khi xây skeleton. Hai loại đều yêu cầu đối chiếu. Phạm vi Unicode
chưa bao trùm hết script combinations, URL shortener sau chuyển hướng hoặc
quan hệ thương hiệu chưa có provenance. Các kết quả chỉ dựa trên URL nhập.

Benchmark 102 ca lịch sử giữ fixture, rule, cách chấm và bảng số liệu cũ. V2
đạt 96/102, precision 98,61%, recall 93,42%, F1 95,95%, và 1/22 negative gắn
nhầm. Kiểm lại E77 với v3 ghi nhận tín hiệu Tiki đã được loại. E81–E85 có
bằng chứng nhắc tên trong nội dung theo phân loại mới. Hai bảng có cách chấm
khác nhau. [Bảng lịch sử](tables/week8_9/brand_benchmark.json) ·
[Holdout v3 và toàn bộ chênh lệch theo ID](tables/week8_9/brand_inspection_v3.json).

1.016 đo offline mỗi engine trên macOS arm64. Nạp v2 123,7 ms. Nạp chỉ mục
v3 bổ sung 43,5 ms. Tra 283 mẫu ứng viên có p95 0,054 ms. RSS đỉnh cả process
benchmark 98,8 MiB. Docker Linux arm64 giới hạn 0,1 CPU và 512 MiB đạt `/ready`
sau 78,9 s tính từ lúc khởi chạy container. Peak cgroup là 176,9 MiB và working
set cuối 174,2 MiB. Trong 12 cặp `/predict` và `/inspect/v3` chạy đồng thời,
Teacher 100–612 ms còn inspection 5–99 ms qua loopback. Web kéo dài chuỗi
probe khởi động lên 85 s tính theo lịch chờ tối thiểu từ kết quả Docker này.

```sh
python scripts/benchmark_brand_inspection_v3.py --output /tmp/phishguard-brand-v3.json
python -m pytest -q tests/test_brand_inspection_v3.py
python scripts/smoke_release.py "$PGVN_API" --origin "$PGVN_WEB" --inspection-v3
```

## B. Toàn vẹn Machine Learning

So `3bce3726bc800b840713d543beb6b7824d77e7c4` với revision backend `29ef06e5`.
12/12 ca HTTP khớp, gồm 10 ca hợp lệ và hai ca lỗi. 10 hàng × 20 cột E2 khớp
cả thứ tự lẫn giá trị. Độ lệch score tối đa bằng 0, tolerance `1e-12`. Teacher
là `teacher-stacking-v2`, quy tắc `score >= threshold`, ngưỡng
`0.6945740700635259` và protocol `full_train_group_oof_fpr_target_0.01`.
Bản Docker vẫn nạp bundle theo lock trong CPython 3.11 và chạy một worker.

| Tệp | SHA-256 |
|---|---|
| Bundle Teacher | `63199c925b28492765019de84c178bd3f8b935a0031f6c960b5db6c31a57c4f1` |
| `stacking.py` | `56267dd25c773a564f5bd441847179e34ec5c2e24c4466f266d01d6fb29f5431` |
| `features.py` | `bb9dffd255a968d536b18e585e23c11a4a6322d53ea095256067aea6c9b001` |
| `brand_features.py` | `c44f8258afe482394a2030ef10dc29946a12c579f08b29f23083422680b7439b` |
| `url_parser.py` | `626164dcf5bdeedda8357218922db1a00729f35d6ce7a19a1cd3b5f0bd8277a8` |
| Reference E2 | `6d434533e479f0f2e1d2602af72f54a1d15677961540684834536ae5d94fbee6` |

Khóa Teacher, Student artifact và manifest cũng khớp checksum baseline.
Các lệnh parity dùng worktree tách riêng ở baseline và test client với
release loader thật. [Script tái lập](../scripts/verify_week8_teacher_boundary.py) ·
[Protocol Teacher](../docs/teacher_v2_release.md).

## C. Thiết kế và tác vụ Web

Vùng quét tập trung kết quả và bước kế tiếp. Điều hướng gồm Kiểm tra, Thương
hiệu, Khám phá, Tiện ích Chrome và Về dự án. Các tab nhập chia URL, tin nhắn,
ảnh/QR, lô và đối chiếu. Các tab kết quả hiển thị tổng quan, bằng chứng theo
brand, URL X-Ray tương tác, ca lịch sử và chi tiết Teacher. Web dùng lại
kết quả giữa các tab và trì hoãn tải mã các trang phụ, câu hỏi, catalog và OCR.

- Kiểm tra nhanh gọi Teacher. Phân tích toàn diện gọi thêm inspection, có tùy
  chọn Similar Cases. Batch xác nhận, chạy tối đa 12 URL tuần tự, báo tiến độ,
  cho phép dừng hàng đợi, thử lại theo lỗi và xuất CSV sạch.
- So sánh hiển thị cấu trúc và phần khác nhau, cùng nút Teacher riêng cho A/B.
  Directory tra cứu cùng catalog với API, xem chuyên ngành, alias và nguồn.
- Privacy Mode che trên màn hình và trong bản xuất. Presentation Mode tăng cỡ
  chữ. Report có bản xem trước, tùy chọn rút gọn hoặc chi tiết, TXT và Markdown.
- Khám phá có 10 câu hỏi, 13 ca mẫu qua màn hình chính, QR chỉ từ dữ liệu
  minh họa cố định. Trang Chrome có ảnh kết quả và ZIP thật dùng Load unpacked.

Nhóm lựa chọn bố cục và trạng thái bằng UI UX Pro Max, Frontend Design và
kiểm Playwright chạy nền. Tab dùng vai trò truy cập có nhãn và trạng thái
selected. Bằng chứng, hàng đợi và lỗi chi tiết dùng chữ bên cạnh tín hiệu màu.
[Design system](../apps/web/design-system/phishguardvn/MASTER.md) ·
[WAI Tabs](https://www.w3.org/WAI/ARIA/apg/patterns/tabs/) ·
[Carbon Data Table](https://carbondesignsystem.com/components/data-table/usage/) ·
[NN/g · Ten Usability Heuristics](https://www.nngroup.com/articles/ten-usability-heuristics/).

[Bằng chứng theo từng thương hiệu trên desktop](figures/week8_9/brand-v3-desktop.png) ·
[Trang kiểm tra trên mobile](figures/week8_9/workspace-v3-mobile.png).
Gói ảnh bàn giao có cả baseline và production, hai theme và các công cụ v3.

### Kiểm tác vụ

| Tác vụ | Bằng chứng kiểm | Điều kiện |
|---|---|---|
| Người mới dán URL và đọc kết luận | Nhập bằng phím, một POST Teacher, nhãn và bước tiếp theo | Chromium desktop/điện thoại giả lập |
| Giảng viên mở ca toàn diện | Teacher, inspection và tra cứu tùy chọn, đổi tab giữ kết quả | Request thật từ Web tới Render |
| Chọn liên kết trong tin nhắn | Nội dung và phần trích xử lý tại chỗ, xác nhận rồi mới gửi URL | Tin nhắn tổng hợp |
| Đối chiếu chữ và QR trong ảnh | OCR tiếng Việt/Anh, decoder QR, xem trước và xác nhận | Ảnh fixture, tệp OCR thật |
| Kiểm tra một lô và phục hồi lỗi | Báo dòng sai và trùng, dừng hàng đợi, gửi lại ca lỗi và kiểm nội dung CSV | API thật và một phản hồi 503 mô phỏng |
| Đối chiếu một cặp và xác minh nguồn | Hiện khác nhau, chọn chạy Teacher mỗi bên, mở nguồn NAPAS trong danh mục | Dữ liệu catalog công khai |
| Học và trình chiếu | Quiz tải sau thao tác, giải thích câu trả lời, tải/đọc QR mẫu, xem giao diện chữ lớn | Phiên trình duyệt dùng riêng |
| Chia sẻ kết quả và cài tiện ích | Markdown đã che, ZIP tải và cài từ profile sạch. Popup Chromium kiểm với Teacher tại chỗ | Quyền HTTPS trên Chrome cần xác nhận ở trình duyệt đồ họa |

Đây là kiểm tác vụ tự thực hiện. Kiểm với người tham gia, thiết bị vật lý và
VoiceOver/NVDA thuộc lượt nghiệm thu độc lập.

## D. Kiểm thử và hiệu năng

Python 669 pass, 3 skip, 1 deselected ở gate cục bộ. Bộ tập trung v3 60 ca.
Flutter 74 test, phân tích tĩnh sạch. Extension có 12 test Node và lượt
Chromium chạy nền với worker/load unpacked, API Teacher thật tại chỗ và
kịch bản 422, 503, timeout rồi thử lại. Harness quan sát request nhằm xác
nhận form và ca mẫu chỉ gửi API đã cấu hình.

Staging và production đều đạt 37/37 kiểm hồi quy và 10/10 kiểm workspace.
Staging dùng các byte lấy từ deployment đã xác minh cùng API Render thật.
Kiểm Chromium ở 11 chiều rộng từ 320 đến 2.560 px, hai theme, chạm dọc và
ngang, zoom tab Chrome 200% với mô phỏng achromatopsia. Widget test kiểm
chữ 200%, reduced motion, tương phản và phản hồi theo trạng thái. Chrome
158 và Firefox 159 chạy ba tác vụ công khai gồm Teacher bằng phím, v3/X-Ray
và directory tải theo yêu cầu. Playwright WebKit 27.2 không tạo được tab
kiểm thử trên máy macOS 14.6.1, kể cả với trang thử độc lập. Môi trường
không có Microsoft Edge.

Qua review hồi quy, phím `/` được sửa để yêu cầu frame trước khi focus.
Tên hộp thoại được đưa vào cây accessibility. Các vùng dữ liệu trong
URL X-Ray và bản xuất riêng tư che hostname cùng path/query/userinfo.
Biểu tượng bộ lọc dùng Material để tránh gọi font dự phòng. CSP của Vercel
chỉ cho phép kết nối cùng origin, API demo và blob trong trình duyệt.

| Hiệu năng Web | Baseline | V3 |
|---|---:|---:|
| `main.dart.js` sau giải nén | 3.114.870 B | 3.288.246 B |
| Transfer ban đầu cùng origin, desktop công khai | 3.370.947 B | 3.424.217 B |
| Trung vị tới nút quét, desktop công khai | 7,42 s | 5,92 s |
| Trung vị tới nút quét, mobile 390×844 giả lập | 521 ms | 627 ms |
| OCR sau khi chọn ảnh, byte đã có tại chỗ | 797 ms | 787 ms |
| p95 khoảng cách khung hình lúc quét | 16,7 ms | 16,7 ms |
| Luồng chính bận trong 54 khung hình lúc quét | 126 ms | 153 ms |
| JS heap tại thời điểm đo lúc quét | 27,56 MB | 31,93 MB |

Mỗi phép đo Web có ba lần chạy với profile mới. Desktop public dao động
1,62–12,81 s ở v3. Quá trình build và chạy các tác vụ khác có thể ảnh hưởng
độ trễ, nên phép đo này chỉ mô tả các lượt đã quan sát. Mobile, OCR và
animation dùng các byte đã đối chiếu tại chỗ. Web tải đầu 53.270 B nhiều hơn.
Phần JavaScript trì hoãn dài 60.588 B. Quy trình OCR, danh mục, quiz và ZIP
được tải theo thao tác. Chưa có số về pin hoặc RAM tổng trên điện thoại thật.

## E. Phát hành

| Dịch vụ | Revision nguồn | Deployment hiện tại | Rollback |
|---|---|---|---|
| Vercel Hobby | `7ca604c43b612e166c342cba698523153624d5b1` | `dpl_9fWggQLjd4EHUrsboS8dEaCFXmRB` | `dpl_G1Zwu56FEP84AZDcETNLdRDM7EZJ` |
| Render Free Singapore | `29ef06e5fa3b2eb84d50b0ba5c923b7687371a96` | `dep-dc9diomtlv9c73espaf0` | `dep-dc96lv8jo6nc73bm2s6g` |

Đối chiếu 55 tài nguyên lấy từ staging. Promote cùng ID và kiểm `main.dart.js`
cùng phần JavaScript trì hoãn qua domain public. Render đạt readiness 204,
Teacher và hai phiên bản inspection phản hồi đúng contract. Web cũ chạy
27 kiểm tra với Render mới trước khi chuyển domain. Smoke v3 xác nhận CORS,
redaction, catalog, directory và Similar Cases. Log Render có startup thành
công và không có OOM trong 80 record đã đọc sau khi kích hoạt triển khai.
Catalog `brand-catalog-v3`, engine `brand-inspection-v3.0.0`, SHA-256 manifest
`a5eadd7721543d831a6a8849b173d156b1491652a8aadfee0f17bd9be3043511`.
[Web public](https://phishguardvn-demo.vercel.app/) ·
[API readiness](https://phishguardvn-api.onrender.com/ready) ·
[Cách rollback](../docs/deployment.md#khi-có-lỗi-hoặc-cần-quay-lại).

## F. Tự audit và bàn giao

| Brand Detector | Điểm / 10 | Bằng chứng |
|---|---:|---|
| Catalog và nguồn | 8 | 1.976 thương hiệu có nguồn, 35 ngành, provenance theo domain. Quan hệ được khai báo còn hẹp. |
| Alias / specificity | 8 | 245 brand có alias. Phần lớn catalog vẫn dùng exact-domain. |
| Exact domain | 9 | 28/28 nhóm reference/subdomain trong holdout và 4/4 shared-hosting. |
| Ngữ cảnh | 9 | 7/7 ca ranh giới, vùng path/query độc lập, tên ngắn theo ngữ cảnh. |
| Typo | 9 | 13/13 ca, chỉ mục ứng viên có trần. |
| Unicode | 8 | Hai danh tính đúng trên nhóm skeleton, H127 lệch loại bằng chứng. |
| Kiểm soát FP | 9 | 0/24 hard negative gắn nhầm. Mẫu tổng hợp còn nhỏ. |
| Giải thích | 9 | Nhóm brand, vùng, khoảng cách, nguồn, version và cờ cắt bớt. |
| Tái lập | 9 | Hai fixture tách biệt, hash và JSON từng sai khác. Còn chờ nhãn độc lập. |
| Hiệu năng và ML | 9 | E2, score, ngưỡng và hash khớp. Có phép đo giới hạn tài nguyên. |
| **Tổng** | **87/100** | Tự đánh giá nội bộ. |

| Web UX | Điểm / 10 | Bằng chứng |
|---|---:|---|
| Visual / nhận diện | 9 | Bảng màu sáng/tối, typography, mascot và sơ đồ kiến trúc có chữ. |
| Tổ chức thông tin | 9 | Điều hướng tác vụ và các tab bằng chứng. Desktop một cột, đối chiếu xếp chồng trên mobile. |
| Luồng chính | 9 | Một POST khi kiểm nhanh, Teacher có kết quả riêng khi lỗi tác vụ bổ sung. |
| Tương tác | 9 | Focus, dừng lô, thử lại, preview, thao tác QR và ảnh kéo thả. |
| Responsive | 9 | Kiểm viewport và zoom bằng Chromium. Cần thiết bị thật. |
| Accessibility | 8 | Tương phản, chữ 200%, ngữ nghĩa, phím và reduced motion. Cần thử công nghệ hỗ trợ thực tế. |
| Nội dung và phục hồi | 9 | Chờ khởi động, lỗi và thao tác tiếp theo có thông báo bằng chữ. |
| Tính năng | 9 | Có toàn bộ nhóm tính năng chính. Xác nhận quyền HTTPS của Chrome cần màn hình đồ họa. |
| Hiệu năng | 8 | Catalog, QR quiz assets và OCR tải theo nhu cầu. Chưa đo pin điện thoại. |
| Polish và nhất quán | 9 | Theme và token dùng chung, che thông tin từ kết quả tới bản xuất. |
| **Tổng** | **88/100** | Tự đánh giá nội bộ. |

Bàn giao Khiêm tại [Issue #39](https://github.com/phuctran33/PhishGuardVN/issues/39)
để xác nhận từ checkout sạch, kiểm quyền HTTPS của Chrome, thử luồng QR/Batch
trên điện thoại và đánh giá nhãn độc lập cho nhóm Unicode/hard negative.
