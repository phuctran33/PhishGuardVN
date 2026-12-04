# QA ca tương tự — Issue #39

Lượt kiểm ngày 28/11 dùng backend PR #41 `89adbc89eeed3a6b4e3b86e2ba663e4d58877347`; thử Web từ PR #40 `4ef609ee3a6842a57b7bf7f561cc4335074b27c0` ghép tạm PR #41 trong checkout riêng, chưa commit. Đây không phải SHA demo cuối. Model Teacher không được nạp trong browser smoke; tra cứu dùng corpus tổng hợp và API thật. Không chạy rebuild corpus/evaluation hay Official Test.

Điều kiện: Windows/PowerShell, Python 3.11 có dependencies `requirements-teacher.txt` và extras `api,test,teacher`; Flutter/Dart, Node và Playwright với Chromium cho browser smoke. Ví dụ giả định hai checkout đã có cạnh repo QA, môi trường Python 3.11 đã kích hoạt và `flutter`, `node`, `npm` có trong PATH. Bắt đầu từng lệnh từ root repo QA. Mỗi block là một dòng; kiểm `$LASTEXITCODE` và ghi log nếu chạy mới.

Kiểm upstream backend tại source PR #41 (mong đợi 81 passed):

```powershell
Push-Location ../PhishGuardVN-w8-phuc-similar-review; $env:PYTHONIOENCODING='utf-8'; $env:PYTHONPATH=(Resolve-Path src).Path; $qaTemp=Join-Path $env:TEMP ('pgvn-pr41-up-'+[guid]::NewGuid().ToString('N')); python -m pytest -p no:cacheprovider -q -rs "--basetemp=$qaTemp" tests/test_similar_cases.py tests/test_api.py tests/test_api_teacher.py tests/test_url_inspection.py --teacher-root . --teacher-api; $qaExit=$LASTEXITCODE; Pop-Location; if ($qaExit -ne 0) { throw 'Backend tests không đạt.' }
```

Kiểm độc lập API (mong đợi 13 passed; đổi `PYTHONPATH` sang `../PhishGuardVN-w8-web-similar-review/src` để kiểm bản ghép tạm):

```powershell
$env:PYTHONIOENCODING='utf-8'; $env:PYTHONPATH=(Resolve-Path ../PhishGuardVN-w8-phuc-similar-review/src).Path; $qaTemp=Join-Path $env:TEMP ('pgvn-pr41-qa-'+[guid]::NewGuid().ToString('N')); python -m pytest -p no:cacheprovider -q -rs "--basetemp=$qaTemp" tests/week8/similar_cases_qa.py
```

Kiểm backend bản ghép tạm PR #40 + #41 (mong đợi 114 passed):

```powershell
Push-Location ../PhishGuardVN-w8-web-similar-review; $env:PYTHONIOENCODING='utf-8'; $env:PYTHONPATH=(Resolve-Path src).Path; $qaTemp=Join-Path $env:TEMP ('pgvn-pr41-combined-'+[guid]::NewGuid().ToString('N')); python -m pytest -p no:cacheprovider -q -rs "--basetemp=$qaTemp" tests/test_similar_cases.py tests/test_api.py tests/test_api_teacher.py tests/test_url_inspection.py tests/test_inspection_catalog.py --teacher-root . --teacher-api; $qaExit=$LASTEXITCODE; Pop-Location; if ($qaExit -ne 0) { throw 'Backend tests không đạt.' }
```

Kiểm Flutter widget Web (mong đợi 7 passed):

```powershell
Push-Location ../PhishGuardVN-w8-web-similar-review/apps/web; flutter pub get --enforce-lockfile; if ($LASTEXITCODE -ne 0) { throw 'Không tải được dependencies.' }; flutter test --no-pub --reporter expanded test/similar_cases_test.dart; $qaExit=$LASTEXITCODE; Pop-Location; if ($qaExit -ne 0) { throw 'Flutter tests không đạt.' }
```

Browser dùng Web build trỏ API `18767`. Chuẩn bị build và dependency Playwright nếu chưa có:

```powershell
Push-Location ../PhishGuardVN-w8-web-similar-review/apps/web; flutter build web --release --no-pub --no-web-resources-cdn '--dart-define=API_BASE_URL=http://127.0.0.1:18767'; $qaExit=$LASTEXITCODE; Pop-Location; if ($qaExit -ne 0) { throw 'Web build không đạt.' }
```

```powershell
npm --prefix tests/week7 ci; npx --prefix tests/week7 playwright install chromium
```

Chạy browser (mong đợi 4 passed); cần hai port localhost `18767` và `13007` đang rảnh. Script tự bật/tắt backend Web, chặn request browser ngoài localhost. Ghi kết quả mới vào `%TEMP%`, không ghi đè evidence đã lưu:

```powershell
$qaPython=(Get-Command python).Source; $qaChrome=node -p "require('./tests/week7/node_modules/playwright').chromium.executablePath()"; $qaOut=Join-Path $env:TEMP ('pgvn-pr41-browser-'+[guid]::NewGuid().ToString('N')+'.json'); node tests/week8/similar_web_smoke.cjs --handoff-root=../PhishGuardVN-w8-web-similar-review "--python=$qaPython" "--chrome=$qaChrome" "--output=$qaOut"
```

Runner yêu cầu checkout ghép tạm có `HEAD=4ef609e` và `MERGE_HEAD=89adbc8`; nếu không, từ chối chạy để tránh báo nhầm SHA. `MERGE_HEAD` nghĩa là Git merge tạm, chưa commit; không thực hiện trên worktree có thay đổi cần giữ nếu chưa kiểm tra. Evidence: [`reports/tables/week8/pr41_similar_cases_qa.json`](../../reports/tables/week8/pr41_similar_cases_qa.json), [`reports/figures/week8/similar_cases_web.png`](../../reports/figures/week8/similar_cases_web.png). Browser kiểm URL lịch sử text, nguồn, empty/invalid/corpus thiếu và không có page error/external browser request. Ảnh hiển thị highlight; kiểm TextSpan offset do Flutter widget tests đảm nhiệm, không khẳng định đã tự động so style pixel browser.


## Android Hy — kiểm commit 267df18

Chạy tại checkout Android riêng đúng `267df18683708f7770badb91603e5a92ef225f39`; chuẩn bị assets theo `mobile/tool/sync_assets.sh` và kiểm hash theo manifest. Trên Windows script có thể cần Bash, `shasum` và Python 3 thực trong PATH; lần QA này script không hoàn tất, xem ma trận. Tại `mobile/app` chạy từng lệnh:

```powershell
flutter test
flutter analyze --no-pub
flutter build apk --debug
```

Để kiểm trên emulator, bảo đảm thiết bị đang chạy rồi cài APK tương ứng bằng `adb install -r`; nếu báo chữ ký không tương thích, xử lý bản cài cũ trước khi tiếp tục. Cài đè không thành công không chứng minh runtime đạt. Kiểm Student mặc định và threshold từ manifest, tắt mạng, Share cold/warm, không URL/nhiều URL, xác nhận trước khi phân tích, X-Ray và lỗi nạp; ghi môi trường, SHA và kết quả từng ca.

### Kết quả emulator 29/11

Emulator riêng `PhishGuard_W8_QA`, Android 17/API 37 x86_64; APK debug SHA-256 `ca4e6037bc086726c08dfa8dc339362bb8d3b38284233b01b3964a52891361e3`. Màn hình xác nhận Student mặc định, ngưỡng manifest, phân tích URL và Share offline; X-Ray hiển thị các trường URL. Lỗi nạp asset mới kiểm bằng widget test. Chi tiết và bằng chứng trong ma trận QA; đây không phải nghiệm thu APK release.

Sau khi khởi động emulator riêng, kiểm tên và ID bằng `flutter devices`. Ví dụ dưới đây dùng ID `emulator-5556`, cần thay theo máy; cài APK debug từ checkout Hy đã build:

```powershell
$adb="$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"; & $adb -s emulator-5556 install ..\..\..\PhishGuardVN-w8-hy-review\mobile\app\build\app\outputs\flutter-apk\app-debug.apk
```

Đường dẫn APK ở trên tính từ `tests/week8`; nếu đứng ở thư mục gốc `PhishGuardVN-khiem-qa`, dùng `..\PhishGuardVN-w8-hy-review\mobile\app\build\app\outputs\flutter-apk\app-debug.apk`. Tắt Wi-Fi và dữ liệu di động trên emulator riêng; mở app và làm theo ma trận. Sau kiểm thử, bật lại mạng cho emulator nếu cần.

### Kiểm lại commit 7c866eb và lỗi asset

Tại checkout Android đúng `7c866eb892ee97c5ff089f3eae34a441b4b391d6`, trong `mobile/app` chạy `flutter analyze --no-pub`, `flutter test --no-pub --reporter expanded` và `flutter build apk --debug --no-pub`. Xem ma trận để phân biệt kết quả của từng SHA.

Từ thư mục gốc QA, lệnh dưới đây build một APK thử với asset Student bị thay đổi một byte, lưu vào thư mục tạm và khôi phục asset cùng APK build trước đó. Chỉ cài APK này lên emulator QA riêng, sau đó cài lại APK bình thường. Không phát hành APK thử:

```powershell
$qaApk=Join-Path $env:TEMP 'phishguard-student-corrupt-qa.apk'; python tests/week8/build_corrupt_student_apk.py --app ..\PhishGuardVN-w8-hy-review\mobile\app --flutter D:\tools\flutter\bin\flutter.bat --output $qaApk
```

Chọn đúng ID emulator QA rồi cài thử, mở app và kiểm thông báo, trạng thái nút phân tích và việc không tự đổi engine. Lệnh bên dưới chỉ là ví dụ: `emulator-5554` phải được xác nhận bằng `adb devices -l` và `adb -s emulator-5554 emu avd name` trước khi chạy.

```powershell
$adb=Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'; & $adb -s emulator-5554 install -r $qaApk
```

Sau đó cài lại APK bình thường đã build bằng `flutter build apk --debug --no-pub`; khi cần, bật lại mạng trên emulator QA.

## Web công khai — bàn giao 04/12, issue #39

Dùng checkout riêng PR #40 tại `3bce3726bc800b840713d543beb6b7824d77e7c4` (mã `apps/web` trùng source `68d174aca4bb2f4c6515a72cbc4fd9a112a4e206`). Cần Python 3.11 có dependency API/Teacher/test, Flutter, Node và Playwright/Chromium. Lệnh dưới giả định checkout đó nằm cạnh repo QA với tên `PhishGuardVN-w9-hung-release-review`, và đang đứng tại root repo QA. Cài Playwright nếu thư mục `tests/week7/node_modules` chưa có:

```powershell
npm --prefix tests/week7 ci; npx --prefix tests/week7 playwright install chromium
```

Chạy 14 ca browser QA độc lập trên domain và API công khai; trong đó một ca so với log X-Ray Android ở SHA `267df18`. Dùng URL mẫu, không mở website đích. Log ghi vào TEMP, không ghi đè kết quả đã lưu:

```powershell
$qaOut=Join-Path $env:TEMP ('pgvn-w9-web-'+[guid]::NewGuid().ToString('N')+'.json'); node tests/week8/production_web_qa.cjs "--output=$qaOut" --handoff-root=../PhishGuardVN-w9-hung-release-review; Write-Host "Log: $qaOut"
```

Kiểm API demo bằng script của Hưng; Render có thể chưa sẵn sàng ngay, ghi cả các lần timeout nếu xảy ra:

```powershell
Push-Location ..\PhishGuardVN-w9-hung-release-review; python scripts/smoke_release.py https://phishguardvn-api.onrender.com --origin https://phishguardvn-demo.vercel.app; $qaExit=$LASTEXITCODE; Pop-Location; if ($qaExit -ne 0) { throw 'API smoke không đạt; xem log.' }
```

Chạy regression source, extension Node và brand benchmark (brand output đặt trong TEMP):

```powershell
Push-Location ..\PhishGuardVN-w9-hung-release-review; $env:PYTHONPATH=(Resolve-Path src).Path; $env:PYTHONIOENCODING='utf-8'; $env:OMP_NUM_THREADS='1'; $env:MPLBACKEND='Agg'; $qaTemp=Join-Path $env:TEMP ('pgvn-w9-pytest-'+[guid]::NewGuid().ToString('N')); python -m pytest -p no:cacheprovider -q -rs "--basetemp=$qaTemp" --teacher-root=. --teacher-api -k 'not test_real_external_bundle_matches_saved_scores'; $qaExit=$LASTEXITCODE; Pop-Location; if ($qaExit -ne 0) { throw 'Pytest không đạt; xem log.' }
```

```powershell
Push-Location ..\PhishGuardVN-w9-hung-release-review; node --test apps/extension/tests/*.test.mjs; $qaExit=$LASTEXITCODE; Pop-Location; if ($qaExit -ne 0) { throw 'Extension tests không đạt.' }
```

Kiểm extension unpacked qua callback chọn link **mô phỏng** và proxy localhost chuyển tiếp API thật; test tạo profile/copy tạm riêng và không sửa extension gốc. Kết quả không xác nhận menu native hoặc UI cấp quyền HTTPS:

```powershell
$qaOut=Join-Path $env:TEMP ('pgvn-w9-ext-'+[guid]::NewGuid().ToString('N')+'.json'); node tests/week8/extension_runtime_qa.cjs "--output=$qaOut" --handoff-root=../PhishGuardVN-w9-hung-release-review; Write-Host "Log: $qaOut"
```

```powershell
Push-Location ..\PhishGuardVN-w9-hung-release-review; $env:PYTHONPATH=(Resolve-Path src).Path; $brandOut=Join-Path $env:TEMP ('pgvn-brand-'+[guid]::NewGuid().ToString('N')); python scripts/verify_brand_catalog.py; if ($LASTEXITCODE -ne 0) { Pop-Location; throw 'Kiểm catalog không đạt.' }; python scripts/benchmark_brand_catalog.py --out $brandOut --rounds 1; $qaExit=$LASTEXITCODE; Pop-Location; Write-Host "Kết quả: $brandOut"; if ($qaExit -ne 0) { throw 'Brand benchmark không đạt.' }
```

Flutter Web: chạy `flutter test` và `flutter analyze --no-pub` tại `../PhishGuardVN-w9-hung-release-review/apps/web`. Kết quả, SHA, giới hạn và các ca còn chờ nằm trong `reports/week8_issue39_test_matrix.md`. Bộ Node extension không thay thế kiểm menu native hoặc Android E2E.
