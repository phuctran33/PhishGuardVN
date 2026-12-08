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

## Kiểm bổ sung bản v3 và Android `7c866eb`

PR #40 cập nhật bản v3 sau lượt 68d174a; kiểm xem Web có đổi bản lần nữa trước khi chạy. Các lệnh dưới giả định checkout `../PhishGuardVN-w9-hung-v3-review` tại `399fd55d907904541df889b95dde357fdff978ae`; artifact JS public từng khớp build local SHA `6b8800aab580804a589d5d909275b03ac2bc98e82128d46e709612142db98562`. Không gán deployment ID chỉ từ hash file JS.

Chạy harness workspace của Hưng qua bản sao QA: so hostname trong dialog và URL đầy đủ sau khi chọn QR; so ZIP với byte Git blob để tránh khác biệt CRLF khi checkout Windows. Cần Node, Git for Windows với `unzip`, Playwright đã cài từ `tests/week7/package-lock.json` và Chromium của Playwright. Kết quả là các nhóm của harness có điều chỉnh, không thay kiểm HTTPS/menu native:

```powershell
$qaOut=Join-Path $env:TEMP ('pgvn-w9-workspace-'+[guid]::NewGuid().ToString('N')); & .\.venv\Scripts\python.exe tests\week8\run_workspace_v3_qa.py --root ..\PhishGuardVN-w9-hung-v3-review --output-dir $qaOut; Write-Host "Bằng chứng: $qaOut"
```

```powershell
$qaOut=Join-Path $env:TEMP ('pgvn-w9-v3-web-'+[guid]::NewGuid().ToString('N')+'.json'); node tests/week8/production_web_qa.cjs "--output=$qaOut" --handoff-root=../PhishGuardVN-w9-hung-v3-review --expected-js=6b8800aab580804a589d5d909275b03ac2bc98e82128d46e709612142db98562 --source-sha=7ca604c43b612e166c342cba698523153624d5b1 --android-evidence=reports/tables/week9/android_7c866eb/xray.xml --android-revision=7c866eb892ee97c5ff089f3eae34a441b4b391d6; Write-Host "Log: $qaOut"
```

```powershell
Push-Location ..\PhishGuardVN-w9-hung-v3-review; python scripts/smoke_release.py https://phishguardvn-api.onrender.com --origin https://phishguardvn-demo.vercel.app --inspection-v3; $qaExit=$LASTEXITCODE; Pop-Location; if ($qaExit -ne 0) { throw 'API v3 smoke không đạt; xem log.' }
```

So fixture brand v3 trên Windows: script upstream dùng module `resource` không có sẵn trên Windows. Adapter dưới dùng đúng thuật toán/fixture upstream và ghi peak RSS là `null` vì không đo, không sửa source Hưng. Số liệu trên fixture tổng hợp không phải độ chính xác thực tế:

```powershell
$qaOut=Join-Path $env:TEMP ('pgvn-w9-brand-v3-'+[guid]::NewGuid().ToString('N')+'.json'); python tests/week8/benchmark_v3_windows.py --root ..\PhishGuardVN-w9-hung-v3-review --output $qaOut --rounds 1; Write-Host "Log: $qaOut"
```

Để tái lập lỗi **thiếu** asset Student, chạy trên checkout Hy `7c866eb` sau khi đã build APK debug bình thường. Script tạo APK QA trong TEMP, khôi phục asset và APK trước đó khi hoàn tất. Chỉ cài APK QA lên emulator riêng; sau kiểm thử phải cài lại APK debug bình thường:

```powershell
$qaApk=Join-Path $env:TEMP 'phishguard-student-missing-qa.apk'; python tests/week8/build_corrupt_student_apk.py --app ..\PhishGuardVN-w8-hy-review\mobile\app --flutter D:\tools\flutter\bin\flutter.bat --output $qaApk --fault missing
```

Kiểm Chrome extension native trên Windows bằng Chrome for Testing có giao diện và Windows UI Automation. Cần Node, Playwright/Chromium đã cài ở `tests/week7/node_modules`, checkout Hưng `../PhishGuardVN-w9-hung-v3-review` đúng `399fd55` và Windows/Chrome tiếng Việt. Lệnh mở cửa sổ Chromium cùng profile tạm riêng; không thao tác trên profile Chrome cá nhân. Trong lúc chạy, tránh thao tác trên cửa sổ QA:

```powershell
$qaOut=Join-Path $env:TEMP ('pgvn-native-extension-'+[guid]::NewGuid().ToString('N')+'.json'); node tests/week8/chrome_extension_native_qa.cjs --handoff-root=../PhishGuardVN-w9-hung-v3-review "--output=$qaOut"; Write-Host "Log: $qaOut"
```

Harness nhấn **Cho phép** trong hộp quyền thật sau khi xác nhận đúng hostname API demo, chọn menu chuột phải thật và đối chiếu kết quả với API. Lượt mất kết nối dùng một server localhost thử nghiệm đã dừng, không dừng API chung. Các file profile tạm được giữ trong thư mục temp, không tự xóa. Có thể kiểm thủ công bằng Chrome: mở `chrome://extensions`, bật Developer mode, **Load unpacked** thư mục `../PhishGuardVN-w9-hung-v3-review/apps/extension`; trong options lưu `https://phishguardvn-api.onrender.com` và đồng ý quyền cho hostname đó. Mở terminal riêng tại root QA và giữ chạy:

```powershell
python -m http.server 18766 --bind 127.0.0.1 --directory tests/week8/fixtures
```

Mở `http://127.0.0.1:18766/extension_context_links.html`. Chuột phải từng link benign/phishing/invalid và vùng text, không mở link đích; đối chiếu hostname, nhãn, model, score và threshold với `/predict`. Để mô phỏng backend dừng mà không dừng API chung, đổi backend extension sang một địa chỉ localhost không có dịch vụ; khôi phục HTTPS sau khi kiểm. Ghi revision, Chrome, kết quả, lỗi và ảnh.

Kiểm Similar Cases trên public v3, gồm response trùng được mô phỏng ở browser và đối chiếu text/nguồn với API:

```powershell
$qaId=[guid]::NewGuid().ToString('N'); $qaOut=Join-Path $env:TEMP "pgvn-w9-similar-$qaId.json"; $qaImg=Join-Path $env:TEMP "pgvn-w9-similar-$qaId.png"; node tests/week8/similar_highlight_qa.cjs "--output=$qaOut" "--screenshot=$qaImg" --expected-js=6b8800aab580804a589d5d909275b03ac2bc98e82128d46e709612142db98562 --source-sha=7ca604c43b612e166c342cba698523153624d5b1; Write-Host "Log: $qaOut; ảnh: $qaImg"
```

APK Release thử của Hy tại GitHub Release `android-w8-trial-2026-11-29` có SHA-256 `c0c730f49151fc9dbcd8c423edf92a0c81434e21a2ac23d9dd772774d23af215`. Để kiểm lại file đã tải trên máy, thay đường dẫn nếu lưu ở vị trí khác:

```powershell
Get-FileHash D:\nmhm\.qa-runtimes\android-w8-trial-app-release.apk -Algorithm SHA256
```

Trên emulator QA riêng, xác nhận đúng thiết bị bằng `adb devices` và `adb -s <id> emu avd name`, cài APK, tắt Wi-Fi và dữ liệu di động trong emulator, mở lại app, nhập `https://example.com/login` rồi bấm Phân tích mà không đổi engine. Lượt đã ghi dùng Student `student-mlp-kd-int8-v1`, threshold `0.72961075`, xem `reports/week8_issue39_test_matrix.md`. Không cài đè app cũ trên emulator đang dùng.

Kiểm Share bằng Android intent: với APK thử đã cài trên emulator QA riêng, thay `emulator-5554` bằng ID đúng sau khi kiểm tên AVD. Các lệnh dưới tắt mạng và đóng app trên **emulator được chọn**; kiểm nội dung trên màn hình rồi tự bấm xác nhận phân tích:

```powershell
$adb='C:\Users\PC\AppData\Local\Android\sdk\platform-tools\adb.exe'; & $adb devices; & $adb -s emulator-5554 emu avd name
```

```powershell
& $adb -s emulator-5554 shell svc wifi disable; & $adb -s emulator-5554 shell svc data disable; & $adb -s emulator-5554 shell am force-stop com.phishguardvn.phishguard_android; & $adb -s emulator-5554 shell am start -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT 'https://example.com/shared' -n com.phishguardvn.phishguard_android/.MainActivity
```

Khi app đang mở, gửi hai URL và chọn một URL, sau đó gửi text không có URL:

```powershell
& $adb -s emulator-5554 shell am start -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT 'https://example.com/one\ https://example.org/two' -n com.phishguardvn.phishguard_android/.MainActivity
```

```powershell
& $adb -s emulator-5554 shell am start -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT 'khong\ co\ duong\ dan' -n com.phishguardvn.phishguard_android/.MainActivity
```

Đây là kiểm intent qua ADB, không phải thao tác Share từ ứng dụng nguồn khác. Bằng chứng, phiên bản APK và ca URL sai cổng nằm trong `reports/tables/week9/android_release_c0c730/`. Số so sánh catalog và nguồn ví dụ nằm trong `reports/week8_issue39_test_matrix.md`; có thể chạy lại benchmark v3 bằng adapter ở trên.

## Android tuần 9 — commit `1573b5e`

Checkout Hy ở `../PhishGuardVN-w9-hy-1573-review`; kiểm `git rev-parse HEAD` trước khi chạy. Assets phải được đồng bộ và kiểm hash như bàn giao Hy. Trên máy QA Windows, `sync_assets.sh` dừng vì thiếu `shasum`/`python3`; đã kiểm riêng Teacher, Student, PSL và reference, không nhận script pass. Tránh chạy script export fixture trong checkout đã sửa: script luôn ghi fixture và không hỗ trợ `--help`.

Chạy trong thư mục `mobile/app` của checkout Hy, sau `flutter pub get --enforce-lockfile`:

```powershell
& D:\tools\flutter\bin\flutter.bat analyze --no-pub
```

```powershell
& D:\tools\flutter\bin\flutter.bat test --no-pub
```

Chạy `& D:\tools\flutter\bin\dart.bat test` trong `mobile/packages/phishguard_features` sau `dart pub get`. Tại root QA, chạy 34 ca Python độc lập (cần dependencies pytest/Teacher như tuần 7):

```powershell
$env:PYTHONPATH=(Resolve-Path ..\PhishGuardVN-w9-hy-1573-review\src).Path; $qaTemp=Join-Path $env:TEMP ('pgvn-qa-1573-'+[guid]::NewGuid().ToString('N')); & ..\.qa-envs\release-311\Scripts\python.exe -m pytest -c ..\PhishGuardVN-w9-hy-1573-review\pyproject.toml -p no:cacheprovider -q -rs "--basetemp=$qaTemp" --teacher-root=..\PhishGuardVN-w9-hy-1573-review tests\week8\test_brand_reference_cases.py tests\week7\inspection_qa.py
```

Build APK QA Windows: đặt `PUB_CACHE` trên cùng ổ với checkout **trước khi** chạy `flutter pub get`, dùng checkout build sạch nếu cache Kotlin đã lỗi. Lượt đã kiểm dùng debug APK hash và emulator được ghi ở `reports/tables/week9/android_1573b5e/qa_summary.json`; không cài đè app cũ. Trên emulator offline, chọn các ảnh trong `mobile/app/test/fixtures/qr/` để kiểm preview, xác nhận Student, ảnh không QR và QR Wi-Fi; ảnh PNG hỏng dùng bytes tổng hợp. Cây UI và giới hạn các ca đã chạy được lưu kèm báo cáo.

Chạy lại parity 54 URL hợp lệ + 9 ca từ chối bằng harness integration độc lập trên **emulator QA riêng**. Lệnh cài app harness vào emulator đã chọn, tắt mạng trong lúc test rồi khôi phục; không dùng emulator chứa app cũ. Cần checkout Student Phúc `../PhishGuardVN-w7-student-mlp-review` tại `bc3a3a7` và cấu hình `PUB_CACHE` trên cùng ổ D:

```powershell
$env:PUB_CACHE='D:\nmhm\.qa-runtimes\w9-pub-cache'; $qaOut=Join-Path $env:TEMP ('pgvn-student-w9-'+[guid]::NewGuid().ToString('N')+'.json'); & ..\.qa-envs\release-311\Scripts\python.exe tests\week8\run_student_parity_1573.py --android-root ..\PhishGuardVN-w9-hy-cleanbuild --student-root ..\PhishGuardVN-w7-student-mlp-review --work-dir ..\.qa-runtimes --output $qaOut --adb 'C:\Users\PC\AppData\Local\Android\sdk\platform-tools\adb.exe' --flutter D:\tools\flutter\bin\flutter.bat --device emulator-5554; Write-Host "Log: $qaOut"
```

Hai lệnh Python trên dùng venv Python 3.11 tại `../.qa-envs/release-311` của máy QA; trên máy khác thay bằng interpreter Python 3.11 đã cài dependencies Teacher/pytest theo hướng dẫn. Đổi ID thiết bị sau khi kiểm `adb devices` và `adb -s <id> emu avd name`. Harness sao chép code Hy, thêm entrypoint/reference QA và bỏ hai widget test gắn UI tuần 7; các ca UI tuần 9 kiểm riêng trên APK debug. Không nhầm harness với APK phát hành.

Đối chiếu Web với cùng ba ảnh Android và XML X-Ray trong bản ghi QA:

```powershell
$qaOut=Join-Path $env:TEMP ('pgvn-web-android-'+[guid]::NewGuid().ToString('N')+'.json'); node tests/week8/production_web_qa.cjs "--output=$qaOut" --handoff-root=../PhishGuardVN-w9-hung-v3-review --expected-js=6b8800aab580804a589d5d909275b03ac2bc98e82128d46e709612142db98562 --source-sha=7ca604c43b612e166c342cba698523153624d5b1 --android-evidence=reports/tables/week9/android_1573b5e/w9-one-xray.xml --android-revision=1573b5e8eda7ebb2a50e9d25fb3badf003cb85cc --qr-valid=../PhishGuardVN-w9-hy-cleanbuild/mobile/app/test/fixtures/qr/qr_url.png '--qr-expected-url=https://example.com/Login?Q=A' --qr-no-code=../PhishGuardVN-w9-hy-cleanbuild/mobile/app/test/fixtures/qr/no_qr_blank.png --qr-non-url=../PhishGuardVN-w9-hy-cleanbuild/mobile/app/test/fixtures/qr/qr_wifi.png; Write-Host "Log: $qaOut"
```

Web công khai có thể thay đổi hoặc chậm. Lỗi bỏ qua tab X-Ray đã được tái hiện: harness cũ kiểm `count()` trước khi Flutter render tab rồi không click. Harness mới chờ response inspection đúng URL và chờ tab hiển thị; không sửa mã sản phẩm. Sau sửa, kiểm riêng 24/24 lượt chuyển và bộ Web đầy đủ 14/14 đạt. Một lượt API/network timeout riêng được UI báo đúng; giữ log và không tự retry để che lỗi dịch vụ.

Chạy riêng X-Ray sau sửa (12 vòng, mỗi vòng hai URL, tổng 24 lượt). `--warmup=true` gọi API thật trước khi chạy để phân biệt khởi động dịch vụ với đồng bộ giao diện; log ghi thời gian preflight và mọi request/response. Không truy cập URL đích:

```powershell
$qaOut=Join-Path $env:TEMP ('pgvn-xray-fixed-'+[guid]::NewGuid().ToString('N')+'.json'); node tests/week8/xray_transition_qa.cjs --mode=synced --warmup=true --iterations=12 "--output=$qaOut"; Write-Host "Log: $qaOut"
```

Đổi `--mode=legacy` để tái hiện harness cũ; lượt đó có thể thất bại có chủ đích và không phải kết quả nghiệm thu. Cả hai mode ghim hash JS v3 đã bàn giao; nếu deployment đổi, phải kiểm lại nguồn trước khi thay hash.
