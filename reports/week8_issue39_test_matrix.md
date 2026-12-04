# Ma trận QA Issue #39 — tuần 8 và tuần 9

Mốc chuẩn bị 25/11/2026; báo cáo thử theo artifact thực có trước 29/11, hoàn thiện nghiệm thu trước 06/12. Tái sử dụng [ma trận tuần 7](week7_test_matrix.md), [báo cáo tuần 7](week7_qa.md) và các fixture/test hiện có. Mỗi lượt chạy phải ghi SHA source, SHA artifact hoặc APK khi có, phiên bản reference/model, thiết bị/OS, runtime, lệnh, log/ảnh, số pass/fail/skip và blocker. Không suy ra pass cho tính năng chưa bàn giao.

## Nền đã kiểm lại ngày 24/11

| Phạm vi | Bản đã kiểm | Kết quả thực tế | Bằng chứng/lệnh |
| --- | --- | --- | --- |
| `/inspect` và bộ 8 ca thương hiệu tổng hợp | Web/backend `5f112fc597339ea213eff3f07c745629cc18d8fc`; reference 45 brand SHA-256 `6d434533e479f0f2e1d2602af72f54a1d15677961540684834536ae5d94fbee6` | 8 ca mới + 1 kiểm hash/count + 25 regression = **34 passed, 0 failed, 0 skipped** trên Windows, CPython 3.11; Teacher thật `teacher-stacking-v2`. Lượt chạy ban đầu không cấu hình Teacher có 33 passed, 1 skipped; đã chạy lại đủ. | [`test_brand_reference_cases.py`](../tests/week8/test_brand_reference_cases.py), [`inspection_qa.py`](../tests/week7/inspection_qa.py); lệnh trong [`tests/README.md`](../tests/README.md#issue-39--kiểm-brandx-ray-tuần-8) |
| QR/Brand/X-Ray Web, Android Teacher/Student | Các SHA và kết quả tuần 7 trong báo cáo | Dùng làm baseline; không gán là kết quả của bản demo hay tính năng tuần 8/9. | [Bằng chứng tuần 7](week7_qa.md) |

**Cách hiểu fixture:** `official` đối chiếu domain với reference, `features` là tín hiệu quy tắc, không phải phán quyết phishing/benign. Không truy cập các URL mẫu. `reference` CSV chứa nguồn/Ngày đối chiếu của từng thương hiệu; `BR-01`/`BR-02` có nguồn chính thức tại dòng Vietcombank, `BR-05`/`BR-06` kiểm quy tắc alias nguyên token đã có trong `tests/test_brand_features.py`. Domain tổng hợp không dùng khẳng định quyền sở hữu. Khi Hưng giao danh mục mở rộng phải lưu version/SHA/nguồn tương ứng, không sửa reference E2 đã freeze.

## Kiểm PR #41 / luồng Web ghép tạm ngày 28/11

Đã kiểm backend Phúc **`89adbc89eeed3a6b4e3b86e2ba663e4d58877347`** và bản ghép tạm **Web `4ef609ee3a6842a57b7bf7f561cc4335074b27c0` + backend `89adbc8`**, chưa tạo merge commit. Windows 11, Python 3.11.14, Flutter 3.47.9/Dart 3.13.7 và Chromium 158.0.8127.18. Kết quả backend upstream **81/81**, QA độc lập **13/13** ở cả hai checkout, backend ghép **114/114**, Flutter widget **7/7**, browser **4/4**. [JSON kết quả/response](tables/week8/pr41_similar_cases_qa.json), [ảnh browser](figures/week8/similar_cases_web.png), [lệnh tái lập](../tests/week8/README.md).

- Browser dùng API thật và corpus tổng hợp, không nạp Teacher; chỉ nhận là kiểm luồng tra cứu, chưa nhận là E2E Teacher/demo SHA. Hai kết quả phản ánh đúng `display_url`/`source`; empty, port lỗi và corpus thiếu hiển thị đúng. Ảnh cho thấy highlight; API test kiểm offsets và Flutter widget test kiểm TextSpan với fixture, chưa tự động so style pixel trên browser.
- Corpus có case ID/hostname trùng bị API từ chối 503; UI khử trùng response theo Flutter widget tests với fixture. Không nhầm hai kiểu trùng này thành một. Kiểm endpoint thật dùng corpus lịch sử gói sẵn chưa thay cho kiểm UI với corpus phát hành, và dữ liệu tổng hợp không dùng đo độ chính xác.
- Các luồng extension, Android Share/Student mặc định, danh mục mở rộng và nghiệm thu SHA demo tiếp tục theo bàn giao tương ứng.

## Các ca chuẩn bị chung

Ký hiệu trạng thái: **Đã kiểm baseline** là chỉ đã kiểm trên bản ghi ở trên hoặc bằng chứng tuần 7; **Chờ bàn giao** là chưa chạy được trên tính năng mới. Nội dung kỳ vọng cho chức năng chưa có contract cần xác nhận khi nhận bàn giao; không tự đặt tên trường API hoặc mặc định thuật toán.

| ID | Luồng / đầu vào | Kết quả mong đợi | Tình trạng và bằng chứng cần thu |
| --- | --- | --- | --- |
| B-01–08 | Official, subdomain chính thức, mạo danh, subdomain gây nhầm, alias nguyên token/gần giống, domain không liên quan, brand trong path | Theo từng kỳ vọng cụ thể trong [`brand_cases.json`](../tests/week8/fixtures/brand_cases.json); kiểm hostname, registrable domain, official IDs, features; tín hiệu quy tắc tách khỏi ML. | **Đã kiểm baseline Web API** 8/8 trên reference 45; cần chạy lại Web/Android và danh mục mới khi được bàn giao. |
| B-09 | Unicode `https://bücher.de/Path?Q=A` và punycode tương ứng | Parser và trường X-Ray nhất quán theo contract; Unicode không tự bị kết luận là độc hại. | **Đã kiểm baseline** qua `inspection_qa.py`; so UI Android chờ APK. |
| B-10 | `http://[2001:db8::1]/vietcombank`, port `99999`, chuỗi rỗng | IP hiển thị đúng theo contract; URL lỗi/rỗng bị từ chối, lỗi không thành kết quả dự đoán. | **Đã kiểm baseline** qua regression tuần 7; chờ UI Android mới. |
| Q-01 | Ảnh `qr_url.png`, `qr_url.jpg`, `qr_url.webp` chứa URL web | Đọc ảnh cục bộ, preview, yêu cầu xác nhận trước phân tích, kết quả từ engine đúng. | **Đã kiểm Web tuần 7**; Android QR chờ Hy. Ảnh gốc: `apps/web/test/fixtures/` tại `5f112fc`. |
| Q-02 | `broken.png`, `no_qr.png`, `qr_text.png`, `qr_bad_scheme.png`, ảnh rỗng | Hiển thị lỗi phù hợp; không gửi phân tích/không crash; có thể chọn lại. | **Đã kiểm Web tuần 7**; Android chờ bàn giao. |
| Q-03 | Đã đọc QR; hủy, chọn lại, sau đó xác nhận | Không phân tích trước xác nhận; xác nhận dùng URL vừa chọn; trạng thái lỗi/đang tải rõ ràng. | **Đã kiểm Web tuần 7**; Android chờ bàn giao, xác nhận phải dùng Student mặc định khi chưa đổi engine. |
| S-01 | Chia sẻ một URL từ app khác khi PhishGuard đóng rồi khi đang mở | URL vào ô nhập; không tự phân tích trước xác nhận; sau xác nhận dùng engine đang chọn, mặc định Student. | **Chờ Hy**: APK/SHA, thiết bị hoặc emulator, log/ảnh và trạng thái mạng. |
| S-02 | Chia sẻ text không URL, URL port sai, text có nhiều URL | Không tự phân tích; thông báo rõ hoặc xử lý theo contract Hy bàn giao; không tự giả định URL nào được chọn. | **Chờ Hy** và thống nhất cách chọn nhiều URL. |
| S-03 | Tắt mạng trước cold start, chia sẻ và xác nhận URL hợp lệ | App Android dùng assets cục bộ, trả kết quả thật; ghi trạng thái mạng trước/trong/sau. | **Chờ APK Share**; offline Teacher/Student của bản cũ không thay thế kiểm luồng Share. |
| U-01 | Cùng URL hợp lệ/lỗi trên Web và Android | Đối chiếu màu, tên luồng, vị trí thông tin, thẻ kết quả, loading/lỗi, độ dễ đọc màn hình điện thoại; ghi ảnh/viewport/thiết bị. | **Chờ UI Android đồng bộ**; không bắt buộc bố cục pixel giống desktop. |
| U-02 | Cùng URL khi Web dùng Teacher, Android mặc định Student | Hiển thị đúng engine/version/threshold; so mỗi output với reference tương ứng, có thể khác nhãn giữa hai model. | **Chờ Android Student mặc định**; regression Teacher tùy chọn và lỗi nạp Student phải rõ. |
| SIM-01 | URL hợp lệ có kết quả tương tự; kết quả ít hơn số yêu cầu | Web hiển thị dữ liệu do API giao, số kết quả thực tế; không tự tạo kết quả. | **Đạt bản ghép tạm**: API và browser thực với corpus tổng hợp trả 2 ca; ghi SHA/response trong JSON. Bản demo cuối còn chờ. |
| SIM-02 | URL sai, fixture trùng, không có kết quả | Lỗi/trạng thái rỗng và cách xử lý trùng đúng contract được bàn giao, không crash. | **Đạt bản ghép tạm**: browser kiểm URL sai/rỗng/corpus thiếu; API từ chối corpus trùng; Flutter test kiểm response trùng bằng fixture. |
| SIM-03 | URL lịch sử và thông tin tương đồng | Đối chiếu nguồn, vùng highlight và URL hiển thị dạng text với payload API. | **Đạt trong phạm vi fixture**: API kiểm offset, browser kiểm nguồn/URL text, ảnh hiển thị highlight; Flutter widget kiểm TextSpan. Chưa tự động so style pixel browser. |
| EXT-01 | Cài extension Chrome unpacked; nhấp chuột phải lên link | Menu chỉ áp dụng đúng ngữ cảnh; gửi URL link đúng backend, hiển thị domain và nhãn đúng `/predict`. | **Chờ Hưng**: build, manifest, cách cài, browser/version, backend/SHA, log/ảnh. |
| EXT-02 | Backend dừng, URL sai; nhấp chuột phải ngoài link | Báo lỗi hoặc không hiện menu theo ngữ cảnh đã chốt; không hiển thị dự đoán giả, có thể thử lại. | **Chờ extension và contract**. |
| CAT-01 | Chạy cùng tập `brand_cases.json` và các ca mới có nguồn trên bản 45 và danh mục mở rộng | Ghi từng case đúng thêm/gắn nhầm thêm, mẫu số từng nhóm, ví dụ và provenance; phân biệt thay đổi danh mục với thay đổi model/rule. | **Chờ danh mục Hưng**; bộ 8 baseline chỉ là mẫu kiểm chức năng nhỏ, không đại diện accuracy. Không gán nhãn thực tế cho domain tổng hợp nếu chưa có căn cứ. |
| REG-01 | Teacher fixtures riêng; Student 54 hợp lệ + 9 rejected; lỗi asset | Teacher và Student khớp reference riêng, version/hash/threshold đúng; Student score delta ≤ `2e-6`, label trùng; thiếu/hỏng asset báo lỗi. | **Đã kiểm bản tuần 7**; chạy lại trên SHA Android tích hợp, cập nhật kỳ vọng Student mặc định. |
| E2E-01 | Web/Chrome/Android trên SHA demo chung | Kết quả từng luồng, ảnh/log, CI, offline và Go/No-Go có thể truy về đúng SHA/artifact; phân biệt host/emulator/thiết bị thật. | **Chờ SHA demo và các bàn giao tương ứng**. |

## Báo cáo từng lượt

Ghi theo mẫu: `ID | SHA source / SHA artifact / reference | input hoặc fixture | expected | actual | pass/fail/skip | OS, runtime, thiết bị | lệnh | log/ảnh | lỗi/blocker`. Nếu test chưa thể chạy, ghi **chờ/blocker**, không tính là pass; skip chỉ ghi khi runner thực sự báo skip. Không ghi thông tin cá nhân hoặc URL nhạy cảm vào log chia sẻ.

## Lệnh kiểm baseline Issue #39

```powershell
$env:PYTHONIOENCODING='utf-8'; $env:PYTHONPATH=(Resolve-Path ../PhishGuardVN-w7-hung-review/src).Path; $qaTemp=Join-Path $env:TEMP ('pgvn-w8-'+[guid]::NewGuid().ToString('N')); & ../.qa-envs/release-311/Scripts/python.exe -m pytest -c ../PhishGuardVN-w7-hung-review/pyproject.toml -p no:cacheprovider -q -rs "--basetemp=$qaTemp" --teacher-root=../PhishGuardVN-w7-hung-review tests/week8/test_brand_reference_cases.py tests/week7/inspection_qa.py
```



## Kiểm Android bàn giao 267df18 — 29/11/2026

- Nguồn Android: `267df18683708f7770badb91603e5a92ef225f39`; checkout riêng, chưa ghép hay commit vào nhánh QA. Windows 11, Flutter 3.47.9 / Dart 3.13.7; emulator Android 17, x86_64. APK debug build tại máy từ SHA này, không phải APK release bàn giao.
- `flutter test`: **164 passed**. Kiểm Student mặc định, lỗi loader, Share và X-Ray ở mức widget; chưa thay thế kiểm thử Android runtime.
- `flutter analyze --no-pub`: **không đạt**, exit 1, ba thông báo `prefer_const_constructors`/`prefer_const_literals_to_create_immutables` tại `lib/src/brand_panel.dart:15,17,19`.
- `flutter build apk --debug`: **đạt**. Sync assets bằng Git Bash trên Windows đã chép file nhưng exit 1 vì thiếu `shasum` và `python3` trỏ WindowsApps. Kiểm riêng kích thước và SHA-256 model Student và PSL theo manifest: hai file khớp. Chưa xác nhận sync script hoàn tất.
- QR và Brand Detector trong SHA này là khung chưa hoạt động theo báo cáo tác giả; kiểm liên nền tảng chờ bản hoàn chỉnh.
- Phúc PR #41 `89adbc89eeed3a6b4e3b86e2ba663e4d58877347`: chạy lại 13 test độc lập đạt; brand baseline 9 test đạt. Web ghép tạm PR #40 là kiểm thăm dò, Hưng chưa bàn giao chính thức cho lượt QA này. Extension, danh mục mở rộng và demo chung vẫn chờ bàn giao.

- Emulator mới `PhishGuard_W8_QA`, Android 17/API 37 x86_64; APK debug SHA-256 `ca4e6037bc086726c08dfa8dc339362bb8d3b38284233b01b3964a52891361e3`. Wi-Fi disabled, mobile_data=0; emulator cũ và dữ liệu được giữ.
- Thủ công runtime: mở nguội, Student `student-mlp-kd-int8-v1` mặc định, threshold 0.72961075; nhập `https://example.com/login` và phân tích offline thấy Student, nhãn benign, score hiển thị 0.053485.
- Share lúc app đóng: `https://example.com/shared` điền vào ô và yêu cầu xác nhận; bấm phân tích offline, Student hiển thị score 0.012133 và ngưỡng 0.72961075. Share khi đang mở với hai URL hiển thị danh sách chọn; chọn URL thứ nhất, sau đó Share văn bản không có URL hiện thông báo và giữ URL cũ.
- X-Ray offline với `https://example.com/one`: hostname/domain `example.com`, subdomain rỗng, path `/one`. Ảnh và cây UI là bằng chứng tại `reports/figures/week8/android_xray_267df18.png` và `reports/tables/week8/android_267df18/`.
- Lỗi Student asset thiếu/hỏng mới kiểm ở mức widget, chưa kiểm bằng APK thực; chưa có APK release và chưa đối chiếu UI Android với bản Web được Hưng bàn giao. QR/Brand Android chưa hoàn thiện. Không xem ca chưa chạy là pass.
- Regression package Dart: `dart test --reporter compact` **294 passed**.

## Kiểm lại Android 7c866eb — 29/11/2026

- Source `7c866eb892ee97c5ff089f3eae34a441b4b391d6` chỉ thay `mobile/app/lib/src/brand_panel.dart` so với `267df18`. Trên Windows, Flutter 3.47.9 / Dart 3.13.7: `flutter analyze --no-pub` **No issues found**, exit 0; `flutter test --no-pub --reporter expanded` **164 passed**; `flutter build apk --debug --no-pub` **đạt**. Ba lint ở lượt trước đã được khắc phục.
- Emulator riêng `PhishGuard_W8_QA`, Android 17/API 37, x86_64; APK debug bình thường SHA-256 `ba508085df6d2ccce39b75e5353c64974f669875169899bb683744115c906cdd`. Khi Wi-Fi và mobile data tắt, Share URL `https://example.com/shared` lúc app đóng điền URL, yêu cầu xác nhận; sau xác nhận Student cho score `0.012133`, ngưỡng `0.72961075`. Cây UI: `reports/tables/week8/android_7c866eb/share_cold.xml` và `share_offline_result.xml`.
- Kiểm lỗi asset: build APK QA từ cùng source, chỉ đảo một byte trong bản sao asset Student để tạo lỗi; SHA-256 APK QA `b8a3f2199d279b434909f1eff1197419887f1793b02dcd2cfc7df2a50156651f`. Trên emulator, app báo `hashMismatch`, nút phân tích bị khóa, không tự chuyển Teacher. Ảnh `reports/figures/week8/android_student_corrupt_7c866eb.png`; cây UI tại `reports/tables/week8/android_7c866eb/student_corrupt*.xml`. Đã khôi phục asset, APK debug và app bình thường. Script tái lập: `tests/week8/build_corrupt_student_apk.py`.
- Kết quả emulator nhiều URL/không URL và X-Ray ở mục trên thuộc `267df18`, không tự tính là chạy lại trên `7c866eb`. Chưa kiểm asset bị thiếu, APK release chính thức, Web/extension được bàn giao hay Android QR/Brand hoàn chỉnh. Chưa đóng toàn bộ issue #39.

## Kiểm Web công khai bàn giao 04/12 — issue #39

| Nội dung | Bản và bằng chứng | Kết quả / giới hạn |
|---|---|---|
| Nguồn Web và bản công khai | Source Hưng bàn giao `68d174aca4bb2f4c6515a72cbc4fd9a112a4e206`; runbook/source tests `3bce3726bc800b840713d543beb6b7824d77e7c4`. `apps/web` không đổi giữa hai revision. Trên domain công khai, `main.dart.js` có SHA-256 `4111fb99345bb3e26b8a3e9eb96ac812453301afd31b7c330896675a11ff0663`, trùng hash bàn giao. | **Đạt đối chiếu file JS**; hash một file không tự chứng minh deployment ID hay mọi asset. Deployment Vercel `dpl_G1Zwu56FEP84AZDcETNLdRDM7EZJ` và Render `dep-dc96lv8jo6nc73bm2s6g` là thông tin Hưng bàn giao, không được xác minh trực tiếp từ dashboard. |
| Web/Teacher/QR/Brand/X-Ray/Similar Cases | Windows x64; Chromium 158.0.8127.18; domain và API công khai; script `tests/week8/production_web_qa.cjs`. [Kết quả](tables/week9/production_web_qa.json), [ảnh 375px](figures/week9/production_web_mobile.png). | **14 pass, 0 fail**: hash JS; nhãn/model/threshold từ API; NAPAS/X-Ray; một ca X-Ray chung Web và log Android cũ (`267df18`) với domain `example.com`, path `/one`; ca tương tự có/rỗng/port lỗi; lỗi 503 được mô phỏng và retry API thật; QR hỏng/không QR/text/URL và xác nhận trước predict; viewport 375px; không page error hoặc truy cập origin ngoài Web/API. Kiểm highlight dừng ở ranges hợp lệ, chưa tự động so màu vùng tô sáng. Đối chiếu một ca Android SHA cũ không phải nghiệm thu APK demo mới. |
| API công khai | `scripts/smoke_release.py` trên revision `3bce372`; [kết quả](tables/week9/api_smoke.json). | Sau khi API sẵn sàng: **đạt** health/readiness, model/hash Teacher, hai nhãn/threshold, invalid port, CORS, NAPAS và Similar Cases. Lần đầu health vượt timeout 15 giây; gọi lại với timeout dài nhận 200 và smoke chạy đạt. Không đủ bằng chứng kết luận nguyên nhân là cold start. |
| Kiểm tra mã nguồn | Windows; Python 3.11.14, Flutter 3.47.9 / Dart 3.13.7; revision `3bce372`. | API/Teacher/inspection/similar focused **115 passed**; full suite **684 passed, 2 skipped, 1 deselected, 4 warnings**. Hai skip: brand parameter rỗng và thiếu handoff notebook; deselect là external parity có chủ đích. Flutter Web **69 passed**, analyze sạch. Extension Node **12 passed**. |
| Extension runtime | Chromium 158; bản unpacked sao chép tạm từ `3bce372`, callback chọn link được gắn công cụ QA; proxy localhost chuyển tiếp tới API công khai. [Log](tables/week9/extension_runtime_qa.json); `tests/week8/extension_runtime_qa.cjs`. | **5 pass, 0 fail**: nạp MV3, kiểm khai báo menu link, hai nhãn/hostname/model/score/threshold khớp API thật, URL lỗi 422, ngắt proxy và retry. Đây là callback mô phỏng, cấu hình backend bằng test và mất kết nối proxy; **chưa kiểm chuột phải native, UI cấp quyền HTTPS hay dừng backend thật**. |
| Browser suite của Hưng chạy lại | Revision `3bce372`, `PGVN_BROWSER_SUITE=ux`, Web/API công khai; [log](tables/week9/upstream_ux_smoke.json). | **10 nhóm kiểm đạt** theo harness của Hưng, có QR/OCR, mobile, theme, lỗi mô phỏng. Đây là chạy lại harness upstream, tách biệt 14 kiểm độc lập ở trên. Trên Windows, lần chạy trực tiếp lỗi do hardcode `/tmp`; dùng lớp tương thích `tests/week8/windows_tmp_compat.cjs` để chạy lại, không sửa source Hưng. |
| Reference 45 vs catalog mở rộng | Fixture 102 ca của bản bàn giao (98 parse được, 4 URL lỗi); manifest catalog SHA-256 `84629d25f71d19a7292a1b9dcf3270ee834c9b8664bd9a3a725209b388fb6265`. [Bảng tổng](tables/week9/brand_benchmark.json), [từng ca](tables/week9/brand_benchmark_cases.csv). | Offline: **46/102 → 96/102** đúng đầy đủ, 50 ca đúng thêm; mỗi bản có 1 ca nhận nhầm, **0 ca nhận nhầm mới**, 22 ca benign-negative. Đây là fixture do upstream chuẩn bị, không phải đánh giá phishing ngoài thực tế; `verify_brand_catalog.py` kiểm cấu trúc/hash, chưa phải độc lập truy lại toàn bộ nguồn domain. Đã đối chiếu ví dụ NAPAS/VietQR với [nguồn NAPAS](https://napas.com.vn/cam-nang-thanh-toan-so), và tên Vietcombank với [tài liệu của Vietcombank](https://www.vietcombank.com.vn/Ibanking20/Documents/Noi_dung_thoa_thuan_su_dung_dich_vu_NHDT.pdf). |

**Còn mở:** kiểm menu extension native với hai nhãn/API, cấp quyền HTTPS và trạng thái backend dừng thật; đối chiếu QR/Brand/X-Ray Android–Web trên cùng input; Android offline trên APK/bản demo mới, các ca chưa bàn giao và biên bản Go/No-Go. Test Node, callback giả lập, browser giả lập lỗi và kết quả tuần 7/8 không thay cho những bước này. Chưa nhận toàn bộ issue #39 hoàn thành.
