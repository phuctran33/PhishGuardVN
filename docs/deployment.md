# Deploy bản demo PhishGuardVN

Web Flutter tĩnh trên Vercel gọi trực tiếp FastAPI qua HTTPS. Render chạy
image `backend` với Teacher, Brand Detector và Similar Cases. Cùng API đó
phục vụ Chrome Extension. Image `fullstack` phục vụ Web và API cùng origin
khi cần demo tại chỗ. Cài [Flutter 3.47.9](https://docs.flutter.dev/install/archive),
CPython 3.11, Docker và CLI của hai nhà cung cấp. SDK Flutter phải trỏ đến
commit `c197ca5199e9ee5661e865596c9c07294dfab51c`.

| Tài nguyên demo | Cấu hình |
|---|---|
| Web public | [phishguardvn-demo.vercel.app](https://phishguardvn-demo.vercel.app/) |
| Vercel project, Hobby | `court-mate/phishguardvn-demo` |
| API public | [phishguardvn-api.onrender.com](https://phishguardvn-api.onrender.com/health) |
| Render service, Free Singapore | `srv-dc96luojo6nc73bm2r1g` |
| Source backend ngày 04/12/2026 | `29ef06e5fa3b2eb84d50b0ba5c923b7687371a96` |
| Source Web ngày 04/12/2026 | `7ca604c43b612e166c342cba698523153624d5b1` |
| Revision dùng cho bản Extension demo | `d5f7a39a1569bcc5f8109a537304bf70b6af98a4` |
| Deployment IDs ngày 04/12/2026 | Render `dep-dc9diomtlv9c73espaf0`, Vercel `dpl_9fWggQLjd4EHUrsboS8dEaCFXmRB` |
| Cặp rollback đã kiểm | Render `dep-dc96lv8jo6nc73bm2s6g`, Vercel `dpl_G1Zwu56FEP84AZDcETNLdRDM7EZJ` |

Web và Extension dùng chung contract Teacher. Web dùng thêm inspection v3
và directory. [Biên bản phát hành v3](../reports/brand_inspection_v3.md#e-phát-hành).

Ứng viên `url-risk-v1` dùng `POST /predict?assessment=v1`. Kiểm cùng SHA của
backend, Web và ZIP Extension trước khi promote. Dành cờ
`PHISHGUARD_EXPERIMENTAL_BRAND_WARNING` cho môi trường nghiên cứu. Holdout
của đợt này chưa đạt tiêu chí phát hành. Bảng trên ghi các mốc demo đã có.
[Kết quả kiểm định](../reports/detection_quality.md)

Ngày 08/12/2026, đối chiếu production cho backend Render `dep-dcbvfi7lk1mc73fqt83g`
và Web Vercel `dpl_52x1YMuQqxHwtedGCvdUaZQGdhFy`. Cả mã nguồn backend
và metadata source SHA của Web trỏ đến `cce694634ba78829a12c4d43957fdf3ac6278505`.
Smoke public của bản này đạt tại API và origin Web đã khai báo.

## Backend Render

1. Chạy workflow **Release checks** trên SHA phát hành. Kiểm tra image tại chỗ bằng `docker build --target backend -t phishguardvn-api .`.
2. Chọn Docker Web Service, repo `phuctran33/PhishGuardVN`, nhánh chứa SHA đã kiểm, Dockerfile và context ở repo root. Dùng lệnh mặc định của image. Đặt health check `/ready` và tắt auto-deploy cho nhánh demo. Chọn Singapore nếu triển khai gần Việt Nam.
3. Đặt `PHISHGUARD_CORS_ORIGINS` thành danh sách origin cần cho Web, cách nhau bằng dấu phẩy. Dùng nguyên origin HTTPS production của Vercel. Khi test local có thể thêm `http://127.0.0.1:3000` hoặc `http://localhost:3000`. Hai hostname này là hai origin riêng.
4. Deploy chính xác revision đã kiểm. Image đã đặt `PHISHGUARD_BUNDLE_FORMAT=teacher`, `PHISHGUARD_TEACHER_ROOT=/app` và dùng `$PORT` do Render cấp. Health check phải trả 204. Dùng lệnh bên dưới với hai biến trỏ tới các origin thật, rồi kiểm SHA và trạng thái **Live** trên dashboard.

```sh
python3 scripts/smoke_release.py "$PGVN_API" --origin "$PGVN_WEB" --inspection-v3
```

Gói Free là lựa chọn cho demo trong quota hiện có. Service có thể ngủ sau 15
phút rảnh. Web thử riêng `/health` trong khi khởi động, trước khi gửi POST chứa
URL. Dùng phép đo Docker giới hạn tài nguyên và log Render để xem thời gian
khởi động từng bản. Mở `/ready` trước buổi demo và kiểm tra một lượt Web.
[Giới hạn Render Free](https://render.com/docs/free).

## Web Vercel

Build từ SHA đã kiểm tương thích với backend. Đặt `PGVN_API` thành origin HTTPS đã xác minh
và đặt `PGVN_VERCEL_PROJECT`, `PGVN_VERCEL_SCOPE` cho project demo đã xác nhận.
`API_BASE_URL` được ghi lúc build. Khi đổi API, build lại Web và cập nhật CORS.
Chính sách `connect-src` trong `deploy/vercel-output.json` cho phép static
origin và origin API demo. Nếu đổi API cho bản Vercel, cập nhật cả origin
trong chính sách này.

```sh
(
  cd apps/web
  flutter pub get --enforce-lockfile
  flutter build web --release --no-pub --no-web-resources-cdn --pwa-strategy=none \
    --dart-define="API_BASE_URL=$PGVN_API"
)
stage=$(mktemp -d)
vercel --cwd "$stage" link --project "$PGVN_VERCEL_PROJECT" --scope "$PGVN_VERCEL_SCOPE" --yes
mkdir -p "$stage/.vercel/output/static"
cp -R apps/web/build/web/. "$stage/.vercel/output/static/"
cp deploy/vercel-output.json "$stage/.vercel/output/config.json"
vercel --cwd "$stage" deploy --prebuilt --prod --skip-domain \
  --meta "phishguardSourceSha=$(git rev-parse HEAD)"
```

Kiểm deployment staged đã `Ready`. Từ thư mục đã liên kết, dùng
`vercel curl / --deployment "$PGVN_DEPLOYMENT_ID"` và đối chiếu với build
local. Kiểm route `/`, JS/WASM, các phần `main.dart.js_*.part.js`, fonts,
worker, bộ câu hỏi, ZIP Chrome và `ocr/{eng,vie}.traineddata.gz`. Có thể tải
về các byte đã xác minh và đặt
`PGVN_STAGED_FILES` thành thư mục đó khi chạy harness. Chromium phục vụ
các tệp này dưới hostname production và gọi trực tiếp Render qua CORS
của origin thật. Preview Vercel vẫn giữ Deployment Protection.

Sau khi đạt kiểm thử staging, promote đúng ID bằng
`vercel promote "$PGVN_DEPLOYMENT_ID"`. Mở trình duyệt mới không đăng nhập,
chạy lại harness với domain chính và bỏ `PGVN_STAGED_FILES`. Kiểm
`/predict`, `/inspect/v3`, `/brand-directory`, `/similar-cases`, QR, OCR,
theme, xuất báo cáo đã che và chiều rộng 320 px. Giữ smoke `/inspect` cho
Web cũ và đo lại khi cần rollback tương thích.
Giữ source SHA và hai deployment ID trong biên bản. [Build Output API](https://vercel.com/docs/build-output-api/v3) · [Promote](https://vercel.com/docs/deployments/promoting-a-deployment).

Cài Playwright và đặt `NODE_PATH` theo mục
[tái lập](../reports/week8_9_hung_verification.md#tái-lập-và-tự-kiểm). Đặt
`PGVN_EVIDENCE_DIR` vào thư mục riêng cho ảnh và JSON của mỗi lượt chạy.

```sh
export PGVN_WEB_URL="$PGVN_WEB" PGVN_API_URL="$PGVN_API"
PGVN_INSPECTION_V3=1 node scripts/qa_week8_browser.cjs
node scripts/qa_brand_v3_browser.cjs
```

## Khi có lỗi hoặc cần quay lại

| Dấu hiệu | Việc kiểm tra |
|---|---|
| Render chưa `Live` | Xem Events và build/runtime logs. Kiểm `$PORT`, exit/OOM, CPU/RAM và đúng revision. |
| `/health` degraded | Đối chiếu CPython 3.11, `requirements-teacher.txt`, hai lock và SHA bundle. |
| `/health` OK nhưng `/ready` 503 | Kiểm catalog, manifest và corpus trong wheel/image. Thử `/inspect`, `/inspect/v3` và `/similar-cases` để xác định phần lỗi. |
| Web báo chưa kết nối | Xác nhận `API_BASE_URL`, TLS và `OPTIONS` từ đúng origin. Kiểm header CORS trên phản hồi lỗi. |
| Web bản cũ hoặc OCR hỏng | Kiểm deployment alias, cache của bootstrap, MIME WASM và cùng origin của worker/tệp ngôn ngữ. Thử trình duyệt ẩn danh. |
| Preview yêu cầu đăng nhập | Xác minh bản staged bằng quyền của project. Chỉ công bố domain demo công khai đã kiểm tra. |
| Chrome báo lỗi quyền | Mở Extension options, lưu lại origin HTTPS và đồng ý quyền cho hostname đó. |

Nếu release mới lỗi, chọn **Rollback** trong lịch sử Render hoặc deploy lại
commit ổn định với `render deploys create SERVICE_ID --commit STABLE_SHA`.
Trên Vercel dùng `vercel rollback DEPLOYMENT_URL`. Nếu contract đổi, chọn cặp
backend và Web tương thích. Chạy lại smoke công khai, đối chiếu SHA Teacher
và mở Web trong cửa sổ ẩn danh. [Rollback Render](https://render.com/docs/rollbacks) · [Rollback Vercel](https://vercel.com/docs/instant-rollback).

Mốc rollback gần nhất là `dpl_GVhfUfRhkMv2nvr9wMPVektGvg2n` từ
`ea21a07561596e912a9d5f8868df8fc8a9d31049`. Bản trước đợt thiết kế là
`dpl_7K25fmd5pN9r9VB9jiHhGqQYNxnX`. Cả hai đã được kiểm với Render
`dep-dc96lv8jo6nc73bm2s6g`.

```sh
docker build --target fullstack -t phishguardvn-demo .
docker run --rm -p 127.0.0.1:8000:10000 phishguardvn-demo
python3 scripts/smoke_release.py http://127.0.0.1:8000
```

Mở `http://127.0.0.1:8000/` để chạy fallback. Có thể cài trước Extension
theo [hướng dẫn](../apps/extension/README.md) và chọn cùng địa chỉ loopback.
