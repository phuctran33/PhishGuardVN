# PhishGuardVN API contract — v1

Contract bàn giao cho #17 và #19; chốt trước implementation trong #15. Base URL local: `http://127.0.0.1:8000`. Không authentication/database. API chỉ phân tích chuỗi offline: mode `teacher` gọi loader/inference chính thức, E1/E2 numeric gọi `prediction.predict_url()`, không mở URL, không DNS/HTTP tới website đích. Không gửi URL nhạy cảm vào demo công khai.

## GET /health

Luôn trả **200** khi tiến trình API hoạt động, kể cả chưa có model. `model_ready` mô tả model. Dùng `GET /ready` để kiểm các tài nguyên của bản demo.

```json
{
  "status": "degraded",
  "model_ready": false,
  "model": null,
  "feature_set": null,
  "protocol": null,
  "artifact_sha256": null,
  "model_error": "not_configured"
}
```

| Trường | Kiểu / ý nghĩa |
|---|---|
| status | `ok` nếu model sẵn sàng, ngược lại `degraded` |
| model_ready | boolean; chỉ true sau khi load, kiểm tra metadata/schema và warm-up inference thật thành công |
| model | string hoặc null; model được chọn trong bundle |
| feature_set | Teacher: preprocessing version từ adapter (hiện `canonical-reference-v1`, canonical text + E2); numeric: `lexical_12`, `e2-brand-v1`; null nếu degraded |
| protocol | Teacher: operating_point_scope từ release lock; numeric: bundle protocol / `week5_e1_audit`; null nếu degraded |
| artifact_sha256 | SHA256 file artifact đã load, hoặc null |
| model_error | null hoặc một trong `not_configured`, `artifact_missing`, `artifact_load_failed`, `artifact_incompatible`; không chứa đường dẫn/exception |

Model được load **một lần trong lifespan startup**, không load theo từng request. `/docs` là Swagger, `/openapi.json` là schema máy đọc được. Đổi artifact/config cần restart API.

## GET /ready

HTTP 204 khi Teacher phát hành, hai catalog Brand Detector và chỉ mục Similar Cases đã sẵn sàng. HTTP 503 khi một trong các tài nguyên này chưa sẵn sàng. Cả hai phản hồi có body rỗng và `Cache-Control: no-store`. Trạng thái được xác định từ startup. Các endpoint nghiệp vụ vẫn có thể phục vụ khi tài nguyên riêng của chúng sẵn sàng.

## POST /predict

Header `Content-Type: application/json`. Body gồm **duy nhất** trường `url` như ví dụ sau.

```json
{"url": "https://example.com"}
```

`url` là chuỗi từ 1–4.096 Unicode code point. API nhận HTTP(S), tên miền trần và dạng `//host`. Các dạng thiếu scheme được phân tích theo giả định HTTP. API từ chối authority có userinfo, dấu gạch chéo ngược, hostname mã hóa phần trăm, dấu chấm cuối, IPv4 dạng rút gọn, cổng sai, khoảng trắng và ký tự điều khiển. Xem [fixture dùng chung](../tests/fixtures/url_input_cases.json).

POST giới hạn 64 KiB và 10 giây để nhận body, kể cả request chia chunk. Body vượt giới hạn trả 413 `REQUEST_TOO_LARGE`. Body đến quá chậm trả 408 `REQUEST_TIMEOUT`. Khi vượt mức xử lý đồng thời, API trả 429 `SERVICE_BUSY` với `Retry-After`. Kết quả và lỗi POST dùng `Cache-Control: no-store`.

- `example.com/path` và `//example.com/path`: được parser thêm scheme để phân tích, không truy cập mạng.
- Unicode hostname, IPv4, IPv6 có ngoặc vuông: chấp nhận nếu parser trả is_valid.
- Port ngoài 0–65535/không phải số, hostname lỗi, suffix không resolve: 422.
- `ftp://example.com`: 422 `unsupported_scheme`; API chỉ phục vụ HTTP(S).
- `http://[2001:db8::1]/`: input kỹ thuật hợp lệ; model không bảo đảm chất lượng trên IP/out-of-distribution.

### 200 — inference thành công

Bảy trường cơ sở dưới đây luôn có mặt; Teacher threshold-rule có thêm `threshold`:

| Trường | Kiểu / ý nghĩa |
|---|---|
| label | `phishing` hoặc `benign`, từ adapter Teacher hoặc estimator numeric, không từ ngưỡng UI |
| model | string, tên model đã load |
| score | số hữu hạn; probability thuộc [0,1], decision_function không bị giới hạn khoảng |
| score_kind | `probability` hoặc `decision_function` |
| score_definition | string giải thích score từ predict_url |
| decision_rule | `estimator.predict` (numeric) hoặc `score >= threshold` (released stacking) |
| threshold | Chỉ có ở threshold-rule: số hữu hạn, giá trị chính xác do release lock/adapter trả; không mặc định 0.5. Numeric estimator.predict bỏ trường này |
| protocol | Teacher: `operating_point_scope` trong release lock; numeric: string theo bundle. `model` Teacher là model_version chính thức |

### Released stacking Teacher

Mode `PHISHGUARD_BUNDLE_FORMAT=teacher` bắt buộc có `configs/teacher_lock.json` trong `PHISHGUARD_TEACHER_ROOT` (default repository root chứa package source). Dùng `from phishguard_vn.teacher import load_teacher; load_teacher(repo_root)`, không load candidate trực tiếp. Loader chính thức kiểm release/candidate-lock/bundle hashes, CPython 3.11, exact runtime libraries, source/preprocessing, E2 reference/order và promotion. Startup warm-up phải thành công mới ready. Lock/model lỗi giữ degraded/503; không fallback v1/E1. Không đặt MODEL_BUNDLE/MODEL_NAME cho mode teacher: artifact và tên do release lock quyết định. Optional MODEL_SHA256 chỉ là pin bổ sung và phải khớp lock.

Sau khi qua kiểm tra URL, API chuyển đúng chuỗi đã nhận cho Teacher. Canonical text và E2 raw là trách nhiệm upstream adapter. Nhãn được giữ nguyên từ adapter, threshold từ lock; numeric E1/E2 vẫn dùng chế độ tường minh. Python 3.12+ bị từ chối, không sửa công thức entropy để load.

Ví dụ Teacher thực tế và parity Python/CLI–HTTP nằm trong [api_smoke.json](../reports/tables/week6/api_smoke.json). Score meta-LR là **điểm chưa hiệu chuẩn**, không là phần trăm an toàn hay xác suất nguy cơ thực tế. Đổi decision_rule/threshold trong v1 là thay đổi bổ sung tương thích cho clients đã cập nhật; Web cũ chỉ nhận estimator.predict cần nâng parser cùng PR #23.

Ví dụ **Teacher thật**, request {"url": "https://example.com/Login?Q=A"}:

```json
{
  "label": "benign",
  "model": "teacher-stacking-v2",
  "score": 0.5760558654872865,
  "score_kind": "probability",
  "score_definition": "Uncalibrated meta-LR score, NOT percent safety",
  "decision_rule": "score >= threshold",
  "protocol": "full_train_group_oof_fpr_target_0.01",
  "threshold": 0.6945740700635259
}
```

Score trên .5 vẫn benign theo operating point của Teacher; client giữ label backend, không tự phân loại lại. Giá trị ví dụ đọc từ smoke record, không phải threshold hardcode trong implementation.

### Bằng chứng E1 lịch sử (09/11/2026)

Ví dụ **inference thật đã kiểm tra trên pipeline E1 local**, không phải kết quả Teacher/external: input `https://example.com`, cache `e1_result.joblib` SHA256 `6bd8324a56bba9f98615599419349947f461f77d6a9e11f578db22836dd6014c`. Adapter chỉ đổi container trong bộ nhớ, không fit/chỉnh weights hoặc thay threshold 0.5. Protocol adapter mô tả nguồn cache, không nhận là protocol ablation E2 của Phúc.

```json
{
  "model": "logistic_regression_balanced",
  "label": "benign",
  "score": 0.4949721386878221,
  "score_kind": "probability",
  "score_definition": "predict_proba cho phishing; chưa hiệu chuẩn nguy cơ thực tế",
  "decision_rule": "estimator.predict",
  "protocol": "week5_e1_audit"
}
```

SVM dùng decision margin: **không** thêm `%` hoặc gọi là xác suất. `probability` là predict_proba của lớp phishing, chưa hiệu chuẩn nguy cơ thực tế. Nhãn benign không đồng nghĩa URL chắc chắn an toàn. Không trả lại raw URL hoặc feature vector trong response.

### Error schema thống nhất

```json
{
  "error": {
    "code": "INVALID_URL",
    "message": "URL không hợp lệ hoặc tên miền không được parser hỗ trợ.",
    "reason": "invalid_port"
  }
}
```

`error.code`, `error.message`, `error.reason` luôn là string. Client nên xử lý theo code/reason; message tiếng Việt là nội dung hiển thị, không chứa raw input, file path, traceback hoặc exception detail.

| HTTP | code | reason / trigger |
|---|---|---|
| 422 | INVALID_REQUEST | `invalid_json`: JSON malformed; `schema_validation`: thiếu/sai kiểu/extra field/url rỗng/whitespace/URL dài quá 4096 |
| 422 | INVALID_URL | `unsupported_scheme`, `invalid_characters`, `invalid_port`, `invalid_hostname`, `unresolved_domain`, `parse_error` |
| 503 | MODEL_UNAVAILABLE | Một trong bốn model_error của /health; input hợp lệ nhưng model chưa sẵn sàng |
| 500 | INFERENCE_FAILED | `prediction_failed`: lỗi inference/response không hợp lệ; không fallback sang nhãn/score giả |
| 500 | INTERNAL_ERROR | `internal_error`: exception ngoài dự kiến, response được che chi tiết |
| 404 | NOT_FOUND | `not_found`: route không tồn tại |
| 405 | METHOD_NOT_ALLOWED | `method_not_allowed`: ví dụ GET /predict; giữ HTTP Allow header |

Thứ tự: validate body → validate URL → kiểm tra model → inference. Vì vậy URL sai vẫn trả 422 khi model chưa cấu hình. Preflight `OPTIONS` thuộc CORSMiddleware: origin không được phép có thể nhận 400 plain text của middleware, không thuộc schema lỗi route nêu trên. Browser không được nhận allow-origin cho origin ngoài allowlist.

Ví dụ không hợp lệ:

```json
{"url": ""}
```

422 INVALID_REQUEST / schema_validation. `{"url":"https://example.com:99999"}` trả 422 INVALID_URL / invalid_port. `{"url":"example.com","model":"x"}` trả 422 vì không cho client chọn artifact/model qua body.

## Cấu hình và chạy local

Python >=3.11, dùng virtual environment. Từ repository root sau khi backend trong #15 được thêm:

```sh
python -m pip install -r requirements.txt
python -m pip install -e '.[api,test]'
export PHISHGUARD_MODEL_BUNDLE=/absolute/path/week5_e2_ablation.joblib
export PHISHGUARD_BUNDLE_FORMAT=v2
export PHISHGUARD_MODEL_NAME=mlp
export PHISHGUARD_MODEL_SHA256=sha256_do_phuc_ban_giao
export PHISHGUARD_CORS_ORIGINS=http://localhost:3000,http://127.0.0.1:3000
python -m uvicorn phishguard_vn.api:app --host 127.0.0.1 --port 8000 --no-access-log
```

Trên PowerShell dùng `$env:PHISHGUARD_MODEL_BUNDLE='C:\path\model.joblib'` tương tự cho biến khác; command pip/uvicorn không đổi. SHA là 64 ký tự hex thực của file; bỏ biến nếu chưa có digest để không dùng placeholder làm cấu hình chạy. Chỉ load joblib local từ người bàn giao tin cậy; request không nhận URL tải model hoặc path artifact.

| Biến | Mặc định / tác dụng |
|---|---|
| PHISHGUARD_MODEL_BUNDLE | Không cấu hình: startup vẫn chạy, health degraded, predict 503 |
| PHISHGUARD_BUNDLE_FORMAT | `v2`: bundle từ Phúc; `week5_e1_audit`: adapter cache E1 hiện có, không phải Teacher |
| PHISHGUARD_MODEL_NAME | model selected trong bundle nếu không đặt |
| PHISHGUARD_MODEL_SHA256 | tùy chọn; nếu đặt phải khớp trước deserialize |
| PHISHGUARD_CORS_ORIGINS | rỗng: không cho browser cross-origin; CSV các origin cụ thể, không dùng wildcard/credentials |

Bundle v2 phải khớp feature order, fitted model/classes 0/1, score kind và protocol. E2 phải là **e2-brand-v1**, reference snapshot khớp reference hiện tại (45 brands), source hashes extractor khớp LF-normalized; v0 không được đổi tên thành v1. Mỗi lần startup thử inference bằng example.com offline trước khi báo ready. Teacher mới thay qua config, không sửa frontend/backend.

Để demo bằng E1 cache có sẵn, đặt bundle path đến `data/interim/week5/e1_result.joblib`, format `week5_e1_audit`, bỏ model_name nếu không override. Adapter chỉ dùng pipeline đã fit/selected_model/feature_names trong cache, đòi threshold 0.5 và Test chưa đánh giá theo scope; không chạy train. Cache không nằm trong Git: clean clone thiếu artifact phải trả degraded/503, không được nhận là demo inference thật đã hoạt động.

```sh
curl http://127.0.0.1:8000/health
curl -X POST http://127.0.0.1:8000/predict -H 'Content-Type: application/json' -d '{"url":"example.com"}'
```

## Bàn giao cho Khiêm

Tests có thể dùng `from phishguard_vn.api import create_app`, rồi `with TestClient(create_app(...)) as client` để chạy lifespan thật. Factory nhận `bundle_path`, `bundle_format`, `model_name`, `expected_sha256`, `cors_origins`; cấu hình truyền trực tiếp ưu tiên hơn biến môi trường. Chi tiết tests hiện có và cách chạy nằm trong README backend. Fixtures giả chỉ dùng trong unit tests, không phải artifact/demo nghiệm thu.

Kiểm tra cả health degraded/503 và model ready; body-invalid phải 422 trước readiness; không echo URL lỗi; CORS đúng allowlist. #17 tiếp tục phụ trách QA/security/CI đầy đủ và clean clone; #15 chỉ bổ sung smoke tests implementation. Sau #19 có hướng dẫn môi trường Web → API → model thật để Khiêm hậu kiểm. Nếu đổi contract, phải cập nhật tài liệu/OpenAPI/tests và ghi rõ thay đổi khi bàn giao; không âm thầm đổi score semantics hoặc error schema.

## POST /inspect — Brand Detector và URL X-Ray

Request dùng `{"url":"…"}` với schema, giới hạn 4.096 ký tự và validation
HTTP(S) như `/predict`. Inspection chạy độc lập với readiness của Teacher.
X-Ray giữ các trường `hostname`, `registrable_domain` (có thể vắng khi là IP),
`subdomain`, `path`, `is_ip` và `scheme_was_added`.

| Trường | Ý nghĩa |
|---|---|
| `scope` | `rule_based_url_inspection`. |
| `catalog_version`, `catalog_status` | `brand-catalog-v2` với `expanded`, hoặc `e2-brand-v1` với `fallback_v1` khi bộ dữ liệu mở rộng thiếu hoặc không qua validation. |
| `reference_sha256`, `reference_brands` | SHA-256 của CSV mở rộng đang dùng và tổng số thương hiệu gồm v1. Ở trạng thái fallback, là SHA-256 và số thương hiệu của v1. |
| `official_brand_ids`, `official_brands` | ID như trước và chi tiết tên/domain đã đối chiếu theo **registrable domain**. |
| `features`, `matches` | Tám tín hiệu inspection và danh sách bằng chứng. Mỗi match có `rule`, `brand_id`, `brand_name`, `key`, `text`, `value`, `official_domains`, tùy chọn `zone` và `distance`. |
| `limitations` | Giới hạn diễn giải thuộc Brand Detector. |

Danh mục mới có bằng chứng phạm vi người dùng Việt Nam cho từng bổ sung.
Nó nhận diện domain chính thức và alias đã tuyển chọn theo ranh giới
token. Một domain tham chiếu có thể vẫn chứa tên thương hiệu khác ở subdomain,
path hoặc query. Trong các trường hợp đó mismatch của brand kia vẫn có thể
xuất hiện. Typo/homoglyph dùng phạm vi v1. `text` của tín hiệu path hoặc mismatch
trả key đã chuẩn hóa để hạn chế lộ giá trị query. Domain khớp danh mục chỉ xác
định root tham chiếu. Nhãn benign/phishing do `/predict` trả về.

Lỗi 422 dùng `INVALID_REQUEST`/`INVALID_URL`. Khi cả reference gốc không đọc
được, trả 503 `INSPECTION_UNAVAILABLE`; không echo đường dẫn local hay exception.
OpenAPI tại `/openapi.json` là schema thực thi.

```sh
curl -s http://127.0.0.1:8000/inspect -H 'Content-Type: application/json' \
  --data '{"url":"https://napas.com.vn/vietcombank"}'
```

Ví dụ trên trả NAPAS theo domain tham chiếu, đồng thời có tín hiệu từ chuỗi
Vietcombank ở path. [Danh mục và fixture QA](../reports/week8_9_hung_verification.md)

## POST /predict?assessment=v1 — Đánh giá rủi ro sản phẩm

Body và các trường ML giống `POST /predict`. Tham số truy vấn `assessment=v1`
yêu cầu thêm đối tượng `risk`. Teacher Stacking v2 sử dụng score gốc và ngưỡng
chính thức `0.6945740700635259`. Cờ `PHISHGUARD_EXPERIMENTAL_BRAND_WARNING=1`
dành cho môi trường đánh giá. [Báo cáo và ngưỡng nghiên cứu](../reports/detection_quality.md)

| Trường trong `risk` | Ý nghĩa |
|---|---|
| `risk_level` | `high_risk`, `caution`, `no_clear_signal` hoặc `inconclusive`. |
| `risk_reasons` | Mã lý do có thứ tự. `model_threshold`, `brand_credential_cue` và `inspection_partial` có thể đồng thời xuất hiện. |
| `hostname` | Hostname ASCII được parser kiểm tra. |
| `policy_version`, `model_version`, `inspection_engine_version` | Phiên bản từng lớp đã sử dụng. |
| `inspection_complete`, `scope_limits` | Tình trạng hoàn tất và những giới hạn đã gặp. |
| `capabilities`, `brand_ids` | Các lớp đã chạy và danh tính catalog liên quan đến dấu hiệu xác thực trên tên miền khác. |

Ứng dụng hiển thị `inconclusive` khi đầu vào bị từ chối hoặc API trả lỗi.
`/predict` tiếp tục dùng mã HTTP và schema lỗi hiện tại. Khi Teacher trả kết
quả nhưng phần catalog bị lỗi, assessment giữ cảnh báo model đạt ngưỡng và
báo tình trạng kiểm tra thiếu. `/ready` yêu cầu Teacher, hai catalog và corpus
Similar Cases.

## POST /inspect/v3 — Bằng chứng theo thương hiệu

Request dùng cùng schema như `/inspect`. Phiên bản `brand-inspection-v3.2.0`
đọc hostname và nội dung theo vùng, đối chiếu từng brand với domain tham chiếu,
và phân biệt site/tenant dưới private Public Suffix List. Teacher chạy độc lập.

| Trường | Ý nghĩa |
|---|---|
| `scope`, `inspection_engine_version` | `rule_based_url_inspection_v3` và phiên bản rule engine. |
| `catalog_version`, `catalog_sha256`, `reference_brands` | Phiên bản `brand-catalog-v3`, hash manifest cùng số thương hiệu. |
| `status`, `findings_truncated` | `ok` hoặc `no_identifiable_brand`, kèm cờ cắt bớt kết quả. |
| `inspection_complete`, `scope_limits` | Độ bao phủ. Có thể quét xong nhưng chỉ trả một phần bằng chứng. |
| `credential_brand_ids` | Alias đặc trưng hoặc skeleton khớp trong nhãn domain/tenant có từ chỉ xác thực cùng nhãn. |
| `official_brand_ids` | Các thương hiệu có domain khớp chính xác bằng ranh giới suffix. |
| `anatomy` | Hostname ASCII/Unicode, registrable domain, subdomain, scheme, cổng, site, tenant, suffix và script. Path, query, fragment và userinfo chỉ có cờ hiện diện. |
| `findings` | Tối đa 16 nhóm brand. Mỗi nhóm có tên, ID, domain tham chiếu và tối đa 5 bằng chứng gồm `type`, `zone`, `rule_id`, `attention`, giải thích, cùng dữ kiện tùy loại. |

Các loại bằng chứng gồm `reference_domain_match`, `hostname_brand_mismatch`,
`possible_lookalike`, `contextual_mention` và `ambiguous_match`. Dấu hiệu từ
path/query chỉ xuất tên chuẩn trong catalog và vùng xuất hiện. Chuỗi quan sát
trong bằng chứng hostname tối đa 63 ký tự. Lỗi validation trả 422 đã làm sạch.
Catalog v3 thiếu hoặc sai hash trả 503 `INSPECTION_UNAVAILABLE`. Web thử
`/inspect` khi máy chủ cũ trả 404 hoặc 405. Hạn mức mỗi URL gồm 32 nhãn
hostname, 32 path segment có nội dung, 32 query field và 24 token mỗi vùng.
Các vùng vượt giới hạn hoặc có mã hóa lỗi được báo trong `scope_limits`.

## POST /brand-directory — Danh mục tra cứu

Body dùng các trường tùy chọn `query` tối đa 120 ký tự, `category`,
`vietnam_scope` và `page` nguyên từ 1 đến 120. Bỏ trống bộ lọc để lấy mọi
ngành/phạm vi. Tìm theo tên, alias hoặc domain, có chuẩn hóa dấu tiếng Việt.
Phản hồi gồm tối đa 18 `entries`, `total`, thống kê, version và ngày rà soát.
Mỗi mục có ID, tên, domain, ngành, phạm vi, aliases, cờ hỗ trợ gần đúng và
nguồn theo domain kèm ngày kiểm chứng. Endpoint trả 503 khi catalog v3 lỗi.

[Kiến trúc, dữ liệu và benchmark](../reports/brand_inspection_v3.md).

## POST /similar-cases

Endpoint từ PR #41 tra cứu TF-IDF theo hostname trên corpus phishing Gold/Silver Train. Chỉ mục được nạp một lần cùng tiến trình. HTTP 503 `SIMILAR_CASES_UNAVAILABLE` nếu không nạp được corpus. HTTP 422 dùng lỗi validation chung.

- Request JSON `{"url":"…"}`. Người dùng chọn **Tìm ca phishing tương tự** để gửi.
- Response 200 gồm `status: "ok"` và `cases` từ 1 đến 5. Khi không có ca phù hợp,
  trả `{"status":"empty","cases":[]}`. API quyết định tiêu chí chọn và thứ tự.
- Mỗi ca có `case_id`, `display_url`, `source`, `cosine_similarity` trong [0, 1]
  và `highlights`. Range `{start,end}` tính theo Unicode code point trên đúng
  chuỗi hiển thị sau khi che dữ liệu. `start` bao gồm, `end` không bao gồm. Range
  sắp tăng, không chồng nhau. API chỉ trả ca có ít nhất một đoạn giống đủ dài.
- `display_url` dùng `hxxp://` hoặc `hxxps://`, dấu chấm hostname thành `[.]`
  (host IDNA dạng ASCII). IPv6 nằm trong ngoặc vuông. Schema hiện tại chỉ trả
  scheme và hostname. Web hiển thị chuỗi dưới dạng văn bản, kèm cosine, nguồn
  và các đoạn được tô sáng.
- Trùng chuỗi hiển thị giữ ca đầu theo thứ tự API. Trùng ID khác URL hoặc sai
  schema báo lỗi. Kết quả Teacher/Brand Detector giữ nguyên khi tra cứu lỗi.
  Web bỏ response cũ khi nội dung URL đổi và có nút retry.
- Cosine similarity đo độ gần chuỗi trong corpus lịch sử. Nguồn ghi nhận do
  endpoint cung cấp. Corpus và benchmark tra cứu thuộc #36.

[Bàn giao corpus và benchmark](../reports/week8_similar_cases.md) · [Fixture schema](../tests/fixtures/similar_cases_v1_example.json)
