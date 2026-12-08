# PhishGuardVN · Kiểm định chất lượng phát hiện

Mốc so sánh là `cce694634ba78829a12c4d43957fdf3ac6278505` trên `main`. Nhánh ứng viên cải thiện độ đúng của Brand Detector và xử lý kết quả thiếu bằng chứng. Hai holdout ngoài dữ liệu PhishVN cho thấy mức cảnh báo hiện tại chưa đáp ứng tiêu chí phát hành. Quy trình tái lập dùng đúng Teacher Stacking v2 và Student MLP KD int8 đã khóa.

## Quyết định sản phẩm

| Trạng thái | Chính sách `url-risk-v1` |
|---|---|
| Nguy cơ cao | Model cho nhãn phishing tại ngưỡng chính thức. Giữ cảnh báo khi lớp kiểm tra thương hiệu bị thiếu. |
| Cần thận trọng | Ứng viên thử nghiệm khi một alias riêng biệt hoặc skeleton Unicode khớp cùng từ chỉ xác thực trong nhãn domain/tenant khác miền tham chiếu. |
| Chưa phát hiện dấu hiệu rõ ràng | Model dưới ngưỡng, đã quét xong phạm vi hỗ trợ và thiếu bằng chứng đủ mạnh để cảnh báo. |
| Chưa thể đánh giá đầy đủ | URL lỗi, model hoặc catalog thiếu, quét dở, hoặc có bằng chứng cần xác minh mà chưa đủ điều kiện cho cảnh báo thử nghiệm. |

Backend dùng `PHISHGUARD_EXPERIMENTAL_BRAND_WARNING=1` và Android dùng `--dart-define=PHISHGUARD_EXPERIMENTAL_BRAND_WARNING=true` để bật thử nghiệm brand. Các ngưỡng score bổ sung nằm trong benchmark. Chế độ phát hành dùng nguyên ngưỡng Teacher `0.6945740700635259` và Student `0.72961075`. Tín hiệu khớp miền tham chiếu chỉ có ý nghĩa với thương hiệu tương ứng. Similar Cases là bằng chứng tham khảo trong luồng sản phẩm.

## Nguồn và khóa đánh giá

| Tập | Khoảng ngày quan sát | Mẫu | Phishing | Benign | Nhóm domain/IP/đầu vào lỗi |
|---|---|---:|---:|---:|---:|
| Development | 2024-07-03 – 2025-04-22 | 5000 | 2500 | 2500 | 4366 |
| Calibration | 2025-06-06 – 2025-09-08 | 3764 | 1264 | 2500 | 3499 |
| Holdout PhreshPhish | 2025-10-01 – 2025-12-16 | 5000 | 2500 | 2500 | 4554 |
| Đối chiếu PhiUSIIL | Kho dữ liệu công bố năm 2024, thiếu ngày từng URL | 5000 | 2500 | 2500 | 4824 |

- PhreshPhish v1.0.1 sử dụng revision `eca603e0ecd4f698f8d4d226c088659e72681239`. Pipeline lấy các cột URL, nhãn, ngày, ID và metadata brand/ngôn ngữ bằng byte range Parquet. PhreshPhish công bố nhãn từ corpus gồm nhiều nguồn phishing và URL benign. Điều khoản CC BY 4.0 kèm phạm vi nghiên cứu chống phishing. [Dalton và cộng sự, bài báo và bộ dữ liệu](https://arxiv.org/abs/2507.10854) · [Dataset card](https://huggingface.co/datasets/phreshphish/phreshphish/blob/eca603e0ecd4f698f8d4d226c088659e72681239/README.md)
- PhiUSIIL là đối chiếu ngoài nguồn, có giấy phép CC BY 4.0. Chỉ dùng `URL` và `label`. Nguồn gán `0` cho phishing và `1` cho benign. Metadata thiếu thời gian từng mẫu và ID chiến dịch. Tệp URL-Phish CC BY 4.0 của PTIT trả HTTP 403 ở đường tải CSV. [UCI dataset 967](https://archive.ics.uci.edu/dataset/967/phiusiil+phishing+url+website) · [URL-Phish](https://data.mendeley.com/datasets/65z9twcx3r/1)
- Loại giao nhau với dữ liệu lịch sử PhishVN và giữa các partition theo raw URL, canonical URL và registrable domain. Giữ URL không hợp lệ trong mẫu. Trường hợp nhãn xung đột được đếm và loại khỏi phép đo. Lấy tối đa 3 URL mỗi nhãn trên mỗi domain và 2.500 mỗi nhãn bằng thứ tự hash cố định. Holdout PhreshPhish loại 7.745 dòng giao domain. PhiUSIIL loại 43.148 dòng giao nhau và 82 dòng nhãn xung đột. [Protocol đã khóa](tables/detection_quality/protocol.json)
- Cả hai holdout dùng nhãn công bố. Chưa có nhãn phân loại riêng credential theft, fraud/abuse và unknown ở cấp URL, cũng chưa chứng minh độc lập theo chiến dịch. PhreshPhish có 1 mẫu trong nhóm `vi` hoặc `.vn`, PhiUSIIL có 8. Các tập này chưa đủ để chấm hiệu quả cho người dùng Việt Nam. Tỷ lệ lấy mẫu cân bằng cũng ảnh hưởng đến precision quan sát được.
- Chốt rule, byte hash đầu vào và ngưỡng trước khi tải và chấm PhreshPhish Test. Trên calibration, ngưỡng phải tăng recall và giữ FPR ≤2%. Cả hai engine đều thiếu operating point bổ sung đạt điều kiện. Phép đo giữ điểm OOF 2% như đối chứng đã định trước. Khoảng tin cậy 95% lấy từ 600 bootstrap ghép cặp theo registrable domain. Mẫu bỏ ngỏ nằm trong mẫu số recall và FPR. Biến động do lựa chọn nguồn và nhãn vẫn nằm ngoài các khoảng này.

## Ngưỡng từ Train OOF

Train OOF có 13.078 mẫu. Teacher dùng lựa chọn tối đa recall trong giới hạn FPR với xử lý score trùng. Student dùng điểm giữa hai score của khoảng vượt qua điểm benign loại kế tiếp, theo selector lưu cùng nghiên cứu int8. Cả hai ngưỡng chính thức tái tạo chính xác.

| Engine | Mục tiêu FPR Train | Ngưỡng | Recall | Precision | FPR | F1 | Balanced accuracy | FN |
|---|---:|---|---:|---:|---:|---:|---:|---:|
| teacher | 1.00% | `0.6945740700635259` | 70.68% | 93.02% | 1.00% | 80.33% | 84.84% | 608 |
| teacher | 2.00% | `0.4692232093337417` | 80.71% | 88.38% | 2.00% | 84.38% | 89.36% | 400 |
| teacher | 3.00% | `0.33690788419792567` | 85.00% | 84.35% | 2.97% | 84.68% | 91.02% | 311 |
| teacher | 5.00% | `0.19709325838911576` | 89.20% | 77.12% | 4.99% | 82.72% | 92.11% | 224 |
| student | 1.00% | `0.72961075` | 68.23% | 92.79% | 1.00% | 78.63% | 83.61% | 659 |
| student | 2.00% | `0.56553913` | 76.08% | 87.76% | 2.00% | 81.51% | 87.04% | 496 |
| student | 3.00% | `0.431061625` | 80.28% | 83.46% | 3.00% | 81.84% | 88.64% | 409 |
| student | 5.00% | `0.286801845` | 85.49% | 76.32% | 5.00% | 80.65% | 90.24% | 301 |

Official Test lịch sử được replay sau bước chọn ngưỡng. Sai khác score tối đa bằng 0 với cả hai model và quyết định khớp 4.332/4.332. Teacher đạt TP 170, TN 3.821, FP 24, FN 317, ROC AUC 0,950609 và AP 0,773794. Student đạt TP 158, TN 3.818, FP 27, FN 329, ROC AUC 0,938338 và AP 0,713659. Các ngưỡng Teacher 2% và 5% tái lập đúng TP/FN/FP 228/259/39 và 315/172/105. Kết quả SVD + HistGB trong brief không có run gốc tương ứng trên `main` để đối chiếu. [Hash artifact và kết quả frozen](../tests/fixtures/frozen_detection_baseline.json) · [Kết quả replay và các điểm lịch sử](tables/detection_quality/holdout.json)

## Holdout PhreshPhish

Cột dưới tính cả cảnh báo đỏ và vàng. Các cấu hình chỉ khác lớp cảnh báo vẫn có cùng kết quả đỏ như engine chính thức. Kết quả đỏ của Android Teacher là 418 TP, 2.211 TN, 289 FP và 2.082 FN. Khoảng tin cậy và metric theo nhóm nằm trong JSON. [Bảng số liệu đầy đủ](tables/detection_quality/holdout.json)

| Cấu hình | TP | TN | FP | FN | Recall | FPR | Phát hiện thêm | Báo nhầm thêm |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Teacher chính thức | 417 | 2211 | 289 | 2083 | 16.68% | 11.56% | 0 | 0 |
| Teacher + score OOF 2% | 687 | 1976 | 524 | 1813 | 27.48% | 20.96% | 270 | 235 |
| Teacher + mọi dấu hiệu brand review cũ | 436 | 2206 | 294 | 2064 | 17.44% | 11.76% | 19 | 5 |
| Teacher + mọi dấu hiệu brand review mới | 436 | 2206 | 294 | 2064 | 17.44% | 11.76% | 19 | 5 |
| Web đầy đủ, policy ổn định | 417 | 2211 | 289 | 2083 | 16.68% | 11.56% | 0 | 0 |
| Web + policy brand thử nghiệm | 417 | 2211 | 289 | 2083 | 16.68% | 11.56% | 0 | 0 |
| Web + brand và score thử nghiệm | 687 | 1976 | 524 | 1813 | 27.48% | 20.96% | 270 | 235 |
| Student chính thức | 348 | 2363 | 137 | 2152 | 13.92% | 5.48% | 0 | 0 |
| Student + score OOF 2% | 535 | 2249 | 251 | 1965 | 21.40% | 10.04% | 187 | 114 |
| Android Student đầy đủ | 348 | 2363 | 137 | 2152 | 13.92% | 5.48% | 0 | 0 |
| Android Student + brand thử nghiệm | 348 | 2363 | 137 | 2152 | 13.92% | 5.48% | 0 | 0 |
| Android Student + brand và score thử nghiệm | 535 | 2249 | 251 | 1965 | 21.40% | 10.04% | 187 | 114 |
| Android Teacher offline | 418 | 2211 | 289 | 2082 | 16.72% | 11.56% | 1 | 0 |
| Android Teacher + brand thử nghiệm | 418 | 2211 | 289 | 2082 | 16.72% | 11.56% | 1 | 0 |
| Android Teacher + brand và score thử nghiệm | 688 | 1976 | 524 | 1812 | 27.52% | 20.96% | 271 | 235 |

| Cấu hình | Recall 95% CI | FPR 95% CI | Tăng recall ghép cặp, điểm % | Tăng FPR ghép cặp, điểm % |
|---|---:|---:|---:|---:|
| Teacher chính thức | 15.12%–18.35% | 10.31%–12.89% | 0.00%–0.00% | 0.00%–0.00% |
| Teacher + score OOF 2% | 25.60%–29.48% | 19.44%–22.39% | 9.51%–12.04% | 8.26%–10.39% |
| Teacher + mọi dấu hiệu brand review mới | 15.89%–19.10% | 10.51%–13.13% | 0.44%–1.12% | 0.04%–0.40% |
| Student chính thức | 12.39%–15.28% | 4.69%–6.38% | 0.00%–0.00% | 0.00%–0.00% |
| Student + score OOF 2% | 19.75%–23.15% | 8.90%–11.20% | 6.41%–8.48% | 3.74%–5.35% |

Trên 4.987 mẫu có score, ROC AUC/AP là 0,581608/0,572959 với Teacher và 0,610173/0,607707 với Student. Recall đọc từ ROC ở FPR ≤1% lần lượt là 2,85% và 3,66%, ở FPR ≤2% là 4,18% và 5,14%. Web giữ 33/5.000 ca inconclusive, trong đó 13 đầu vào không hợp lệ. Inspection trả 21 ca quét một phần và ghi nhận 0 lỗi runtime. Teacher bắt riêng 195 ca dương và Student bắt riêng 126 ca dương trên cùng mẫu. Các ca chỉ một engine cảnh báo trong lớp benign là 194 và 42.

Đối chiếu PhiUSIIL cho Teacher 679 TP, 2.073 TN, 427 FP, 1.821 FN và cho Student 806 TP, 1.850 TN, 650 FP, 1.694 FN. FPR đỏ lần lượt 17,08% và 26,00%. Nhánh brand thử nghiệm thu hẹp điều kiện cảnh báo, chưa thu thêm TP trên hai holdout. Các cấu hình OR brand rộng là đối chứng nghiên cứu. Gói điểm bổ sung tăng cả TP và FP vượt ngân sách. Cả hai model đã vượt FPR đỏ 1% ở điểm chính thức, nên thêm cảnh báo không thể đưa FPR đỏ xuống mục tiêu trong các cohort này.

Trong Train OOF, quantization int8 lệch trung bình 0,00008015, p95 0,00041821 và tối đa 0,00202859 so với float32. Một mẫu benign chuyển từ FP thành TN tại ngưỡng Student. Trên PhreshPhish, Student Python và Dart khớp toàn bộ nhãn và score lệch tối đa 2,22×10⁻¹⁶. Teacher có 42/4.987 score lệch trên 10⁻⁹, tối đa 0,100785, và 1 nhãn dương đổi ở Android. PhiUSIIL có 91/5.000 score Teacher lệch trên 10⁻⁹ và 0 nhãn chính thức đổi. Giữ các sai khác trong hồ sơ kiểm định.

## Brand Detector

- Hỗ trợ tối đa bốn từ chỉ ngữ cảnh bám hai phía alias duy nhất. Tách từng nhãn hostname và tiếp tục tìm Unicode/lỗi gõ ở token khác khi có match trực tiếp. Chỉ dò typo trên hostname bằng chỉ mục xóa, OSA và tối đa 40 ứng viên. Sau khi bỏ affix trung tính, phép dò gần đúng cần thêm ngữ cảnh xác thực. Apple Bank là ca kiểm soát gần tên LPBank. [Apple Bank](https://www.applebank.com/)
- Catalog có 1.976 thương hiệu, 1.988 domain, 245 thương hiệu có alias và 221 có near-match. Các alias riêng tăng từ 283 lên 286, chỉ mục gần đúng tăng 238 lên 241. Thêm cụm DVCQG, eTax Mobile và Vietnam Post dựa trên nguồn chủ quản. Kiểm tra loader và danh mục cho toàn bộ 1.988 mapping, gồm dạng domain, provenance đã lưu, trùng ownership và xung đột alias. Không phát hiện domain có nhiều owner trong snapshot. Việc xác thực ownership live chỉ áp dụng cho nguồn được mở để bổ sung alias. [DVCQG](https://vpcp.dichvucong.gov.vn/p/home/dvc-dich-vu-cong-truc-tuyen.html) · [Cục Thuế](https://hoadondientu.gdt.gov.vn/) · [Vietnam Post](https://vnpost.vn/vi/hoat-dong-nganh/ra-mat-thuong-hieu-buu-dien-viet-nam)
- Ở bộ 18 ca mới, bản cũ khớp toàn bộ bằng chứng 9/18 và bản mới 18/18. Bộ 132 ca lịch sử giữ 118/132 với 83 TP, 0 FP và 14 FN theo cặp danh tính. 14 trường hợp hostname dấu chấm cuối bị parser strict hiện hành từ chối ở cả hai bản, giải thích phần lớn chênh lệch với báo cáo cũ 131/132. Các ca này đo nhận diện bằng chứng URL, không định lượng recall phishing ngoài thực tế. [So sánh và fixture](tables/detection_quality/brand.json) · [Ca kiểm thử](../tests/fixtures/brand_quality_cases.json)
- Trả cờ hoàn tất riêng với cờ cắt số mục hiển thị. Cảnh báo nếu gặp giới hạn nhãn hostname, token, path, query, encoding hoặc ứng viên gần đúng. Android dùng cùng snapshot alias, skeleton và PSL riêng cho tenant. Web còn trả nhóm hệ chữ và bảng quan hệ bên thứ ba.

## Runtime, bản bàn giao và reputation

| Phép đo | p50 | p95 |
|---|---:|---:|
| Teacher Python, suy luận một URL | 4.441 ms | 10.044 ms |
| Web Brand Detector | 0.146 ms | 0.429 ms |
| Teacher Dart | 0.137 ms | 0.403 ms |
| Student Dart | 0.036 ms | 0.093 ms |
| Brand Detector Dart | 0.054 ms | 0.157 ms |

Bộ Brand 132 ca chạy trong cùng điều kiện đo cho p95 cũ 0,1171 ms và mới 0,1178 ms. Peak RSS cả tiến trình lần lượt 121,0 MiB và 118,5 MiB. Backend image giới hạn 0,1 CPU và 512 MiB đạt `/ready` sau 80,6 s, peak cgroup 177,7 MiB, smoke từ origin đã khai báo thành công. File bundle Teacher Python 2.130.586 byte, Student int8 283.334 byte. Catalog offline 805.346 byte, gồm chỉ mục gần đúng và bảng Unicode. Latency suy luận và Brand đo trên máy macOS ARM64, ngoài đường truyền.

Backend công khai trả `/ready` 204 và smoke bản cloud baseline đạt. Render đang phục vụ `dep-dcbvfi7lk1mc73fqt83g` từ `cce694634ba78829a12c4d43957fdf3ac6278505`. Alias Web Vercel trả bản `dpl_52x1YMuQqxHwtedGCvdUaZQGdhFy` ở trạng thái READY với metadata phishguardSourceSha khớp SHA trên. [Render](https://dashboard.render.com/web/srv-dc96luojo6nc73bm2r1g/deploys/dep-dcbvfi7lk1mc73fqt83g) · [Web công khai](https://phishguardvn-demo.vercel.app/)

Chrome và Web hiện cùng contract risk. Browser acceptance gồm 12 nhóm kiểm Web và 10 nhóm kiểm Extension. Phép đo Web kiểm batch retry/cancel, URL comparison, Brand, X-Ray, QR, OCR, báo cáo đã che và stale focus. Kiểm Extension qua Chromium và Teacher thật, gồm mất kết nối, 503, 500, JSON sai, timeout và retry. Android build ARM64 dùng khóa QA riêng cho candidate và kiểm chính file đã ký trên emulator. Chữ ký phát hành theo khóa dự án và kiểm trên điện thoại vật lý là điều kiện còn thiếu.

PhishTank có snapshot verified, cập nhật theo giờ, hỗ trợ thử nghiệm preload trên bản offline. Tích hợp cần quota theo khóa, tuổi snapshot, chính sách thời hạn/timeout, và benchmark nguồn độc lập. Google Safe Browsing v5 giới hạn sử dụng phi thương mại, có tra hash prefix và điều kiện cập nhật dữ liệu cảnh báo. Google Web Risk cần đánh giá quota/chi phí riêng. Tra hash prefix giúp giảm dữ liệu gửi đi nhưng vẫn có metadata mạng, cache expiry và phụ thuộc mạng. Bản ứng viên dùng dữ liệu URL tại chỗ. Chưa có bằng chứng định lượng để thêm reputation. [PhishTank Developer Information](https://phishtank.org/developer_info.php) · [Điều khoản PhishTank](https://phishtank.org/terms.php) · [Safe Browsing v5](https://developers.google.com/safe-browsing/reference) · [Điều khoản Safe Browsing](https://developers.google.com/safe-browsing/terms) · [Web Risk](https://cloud.google.com/web-risk/pricing)

## Tự chấm nghiệm thu

| Chất lượng phát hiện | Điểm |
|---|---:|
| Hiệu quả và kiểm soát báo nhầm | 1/5 |
| Nhãn và tổng quát hóa | 1,5/3 |
| Parsing và Brand Detector | 2,5/3 |
| Runtime, đa nền tảng và tình trạng thiếu dữ liệu | 1,5/2 |
| Decision policy và bằng chứng tái lập | 1,5/2 |
| **Tổng** | **8/15** |

| Tổ chức repo | Kiến trúc | ML | Phát hiện | Web | Android | Đồng bộ | QA | CI/CD | Tài liệu | Tổng |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 8,5/10 | 8,5/10 | 12,5/15 | 8/15 | 9/10 | 8,5/10 | 8/10 | 9/10 | 4/5 | 4,5/5 | **80,5/100** |

Ưu tiên tiếp theo là thu một corpus Việt Nam độc lập theo thời gian và domain, có nhãn credential phishing đối chiếu được, URL đầy đủ và trang đăng nhập hợp lệ làm hard negative. Mốc phát hành cần có bằng chứng FPR đỏ trong ngân sách và chẩn đoán nhánh Tree/feature gây lệch Teacher Python–Dart trên development.

## Tái lập

Dùng CPython 3.11, dependencies trong `requirements-teacher.txt`, `.[api,test,teacher]` và thêm `pyarrow` cho bước chiếu metadata. Đặt tệp tải ngoài repository. Cài Flutter/Dart theo README và chạy `flutter pub get --enforce-lockfile` trong `mobile/app` sau khi sync asset.

```sh
git worktree add --detach ../pgvn-base cce694634ba78829a12c4d43957fdf3ac6278505
git worktree add --detach ../pgvn-student-study 8389b371728d4aab8246c0cf9606eb788a8e0365
bash mobile/tool/sync_assets.sh
bench_dir=$(mktemp -d)
python scripts/fetch_phreshphish_urls.py "$bench_dir/train.csv" train-000 train-010 train-027 train-043
OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 python scripts/benchmark_risk_policy.py development \
  --development "$bench_dir/train.csv" --research ../pgvn-student-study --baseline ../pgvn-base \
  --lock "$bench_dir/protocol.json" --output "$bench_dir/development.json"
python scripts/fetch_phreshphish_urls.py "$bench_dir/test.csv" test-000 test-004 test-009 test-013
OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 python scripts/benchmark_risk_policy.py holdout \
  --development "$bench_dir/train.csv" --holdout "$bench_dir/test.csv" --uci "$phiusiil_archive" \
  --research ../pgvn-student-study --baseline ../pgvn-base \
  --lock "$bench_dir/protocol.json" --output "$bench_dir/holdout.json"
```

`phiusiil_archive` trỏ tới ZIP của UCI, SHA-256 `0a639fd03aea6308c5b1c10c92aa23c2ce1505447a9137271865cd0badc9a59a`. Kết quả phát hành giữ ba tệp tổng hợp và so sánh Brand. Chạy cùng thời điểm và cấu hình máy khi so latency. [Development](tables/detection_quality/development.json) · [Holdout](tables/detection_quality/holdout.json) · [Protocol](tables/detection_quality/protocol.json)

Khung đánh giá nguồn, sai lệch và tính độc lập theo hướng dẫn Scientific Critical Thinking của Scientific Agent Skills. [Kassis và cộng sự, 2026](https://doi.org/10.48550/arXiv.2609.00065)
