"""Local Week 6 API. Offline features and existing inference only; never train/fetch URLs."""
from __future__ import annotations

from contextlib import asynccontextmanager
import hashlib
import json
import math
import os
from pathlib import Path
from threading import BoundedSemaphore
from typing import Literal
from urllib.parse import urlsplit
import warnings

import anyio
import joblib
from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, Response
from pydantic import BaseModel, ConfigDict, Field, FiniteFloat, StrictStr, field_validator, model_validator
from sklearn.exceptions import InconsistentVersionWarning
from starlette.exceptions import HTTPException
from threadpoolctl import threadpool_limits

from phishguard_vn.features import CANDIDATE_FEATURES
from phishguard_vn.prediction import predict_url
from phishguard_vn.risk_policy import InspectionSignal, ModelSignal, assess_risk
from phishguard_vn.similar_cases import CORPUS_PATH, SimilarCasesIndex
from phishguard_vn.url_input import MAX_URL_LENGTH, parse_product_url
from phishguard_vn.inspection_catalog import active_catalog
from phishguard_vn.inspection_catalog_v3 import active_catalog_v3
from phishguard_vn.url_inspection import inspect_with_catalog
from phishguard_vn.url_inspection_v3 import inspect_url_v3

# Covers a maximum-length URL even when all code points use JSON surrogate escapes.
MAX_BODY_BYTES = 64 * 1024


class PredictRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    url: StrictStr = Field(min_length=1, max_length=MAX_URL_LENGTH)

    @field_validator("url")
    @classmethod
    def nonempty(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("empty_url")
        return value


class RiskResponse(BaseModel):
    risk_level: Literal["high_risk", "caution", "no_clear_signal", "inconclusive"]
    risk_reasons: list[str]
    hostname: str | None
    inspection_complete: bool
    policy_version: str
    model_version: str | None
    inspection_engine_version: str | None
    capabilities: list[str]
    scope_limits: list[str]
    brand_ids: list[str]


class PredictionResponse(BaseModel):
    label: Literal["benign", "phishing"]
    model: str
    score: FiniteFloat
    score_kind: Literal["probability", "decision_function"]
    score_definition: str
    decision_rule: Literal["estimator.predict", "score >= threshold"]
    protocol: str
    threshold: FiniteFloat | None = None
    risk: RiskResponse | None = None

    @model_validator(mode="after")
    def probability_range(self):
        if self.score_kind == "probability" and not 0 <= self.score <= 1:
            raise ValueError("invalid_probability")
        if self.decision_rule == "score >= threshold":
            if (self.score_kind != "probability" or self.threshold is None
                    or not 0 <= self.threshold <= math.nextafter(1., math.inf)):
                raise ValueError("invalid_threshold_contract")
        elif self.threshold is not None:
            raise ValueError("unexpected_threshold")
        return self


class ErrorDetail(BaseModel):
    code: str
    message: str
    reason: str


class BrandMatch(BaseModel):
    rule: str
    brand_id: str
    brand_name: str
    key: str
    text: str
    value: FiniteFloat
    distance: int | None = None
    zone: Literal["domain", "subdomain", "path", "query"] | None = None
    official_domains: list[str]


class OfficialBrand(BaseModel):
    brand_id: str
    brand_name: str
    official_domains: list[str]


class InspectionResponse(BaseModel):
    scope: Literal["rule_based_url_inspection"]
    hostname: str
    registrable_domain: str | None
    subdomain: str
    path: str
    is_ip: bool
    scheme_was_added: bool
    reference_sha256: str
    reference_brands: int
    catalog_version: str
    catalog_status: Literal["expanded", "fallback_v1"]
    official_brand_ids: list[str]
    official_brands: list[OfficialBrand]
    features: dict[str, FiniteFloat]
    matches: list[BrandMatch]
    limitations: list[str]


class BrandEvidenceV3(BaseModel):
    type: Literal["reference_domain_match", "hostname_brand_mismatch", "possible_lookalike",
                  "contextual_mention", "ambiguous_match"]
    zone: Literal["domain", "subdomain", "tenant", "path", "query"]
    rule_id: str
    attention: Literal["info", "review"]
    explanation: str
    alias: str | None = None
    observed: str | None = None
    distance: int | None = None
    scripts: list[str] | None = None
    relationship_source: str | None = None


class BrandFindingV3(BaseModel):
    brand_id: str
    name: str
    reference_domains: list[str]
    evidence: list[BrandEvidenceV3]


class AnatomyV3(BaseModel):
    hostname: str
    unicode_hostname: str
    registrable_domain: str | None
    subdomain: str
    public_suffix: str | None
    site_domain: str | None
    tenant_domain: str | None
    provider_suffix: str | None
    private_suffix: bool
    is_ip: bool
    scheme: Literal["http", "https"]
    scheme_was_added: bool
    port: int | None
    path_present: bool
    query_present: bool
    fragment_present: bool
    userinfo_present: bool
    script_groups: list[str]


class InspectionV3Response(BaseModel):
    scope: Literal["rule_based_url_inspection_v3"]
    inspection_engine_version: str
    catalog_version: str
    catalog_sha256: str
    reference_brands: int
    official_brand_ids: list[str]
    status: Literal["ok", "no_identifiable_brand"]
    findings_truncated: bool
    inspection_complete: bool
    scope_limits: list[str]
    credential_brand_ids: list[str]
    findings: list[BrandFindingV3]
    anatomy: AnatomyV3
    limitations: list[str]


class BrandDirectoryRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    query: StrictStr = Field(default="", max_length=120)
    category: StrictStr = Field(default="", max_length=64)
    vietnam_scope: StrictStr = Field(default="", max_length=64)
    page: int = Field(default=1, ge=1, le=120, strict=True)


class SimilarCaseHighlight(BaseModel):
    start: int
    end: int


class SimilarCaseResult(BaseModel):
    case_id: str
    display_url: str
    source: str
    cosine_similarity: FiniteFloat = Field(ge=0, le=1)
    highlights: list[SimilarCaseHighlight]


class SimilarCasesResponse(BaseModel):
    status: Literal["ok", "empty"]
    cases: list[SimilarCaseResult]


class ErrorResponse(BaseModel):
    error: ErrorDetail


class HealthResponse(BaseModel):
    status: Literal["ok", "degraded"]
    model_ready: bool
    model: str | None
    feature_set: str | None
    protocol: str | None
    artifact_sha256: str | None
    model_error: str | None


def error(status: int, code: str, message: str, reason: str, headers=None):
    return JSONResponse(status_code=status, content={"error": {
        "code": code, "message": message, "reason": reason}},
        headers={"Cache-Control": "no-store", **(headers or {})})


class LimitPostBody:
    """Bound concurrent analysis and JSON bodies before reading them."""

    def __init__(self, app):
        self.app = app
        self.in_flight = 0

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or scope["method"] != "POST":
            await self.app(scope, receive, send)
            return

        if self.in_flight >= 16:
            await busy()(scope, receive, send)
            return
        self.in_flight += 1
        try:
            body = bytearray()
            too_large = False
            try:
                with anyio.fail_after(10):
                    while True:
                        message = await receive()
                        if message["type"] == "http.disconnect":
                            return
                        chunk = message.get("body", b"")
                        if len(body) + len(chunk) > MAX_BODY_BYTES:
                            too_large = True
                            break
                        body.extend(chunk)
                        if not message.get("more_body", False):
                            break
            except TimeoutError:
                response = error(408, "REQUEST_TIMEOUT", "Yêu cầu đến quá chậm.", "body_timeout")
                await response(scope, receive, send)
                return

            if too_large:
                response = error(413, "REQUEST_TOO_LARGE", "Nội dung yêu cầu quá lớn.", "body_too_large")
                await response(scope, receive, send)
                return
            payload = bytes(body)

            async def replay():
                nonlocal payload
                if payload is None:
                    return await receive()
                message = {"type": "http.request", "body": payload, "more_body": False}
                payload = None
                return message

            await self.app(scope, replay, send)
        finally:
            self.in_flight -= 1


def busy():
    return error(429, "SERVICE_BUSY", "Máy chủ đang xử lý yêu cầu khác. Hãy thử lại.",
                 "concurrency_limit", headers={"Retry-After": "1"})


def _validated_url(value: str):
    parsed = parse_product_url(value)
    if parsed.is_valid:
        return value, None
    return value, error(422, "INVALID_URL", "URL không hợp lệ hoặc hostname không được hỗ trợ.",
                        parsed.error_reason or "invalid_hostname")


def _adapt_e1_cache(cache: dict) -> dict:
    """Container adapter for an EXISTING fitted H5.1 pipeline, not a Teacher export.

    No estimator clone/fit, weights, feature formula or decision threshold changes.
    The protocol name identifies this adapter, not Phuc's E2 ablation protocol.
    """
    if cache.get("decision_threshold") != 0.5 or cache.get("scope", {}).get("test_evaluated") is not False:
        raise ValueError("Unsupported E1 cache scope/threshold")
    name = cache["selected_model"]
    return {"feature_set": "lexical_12", "feature_names": cache["feature_names"],
            "selected_model": name, "models": {name: cache["pipeline"]},
            "score_kinds": {name: "probability"}, "protocol": "week5_e1_audit"}


def _validate_bundle(bundle: dict, model_name: str | None) -> str:
    if not isinstance(bundle, dict) or not isinstance(bundle.get("protocol"), str) or not bundle["protocol"].strip():
        raise ValueError("Missing bundle metadata")
    if bundle.get("feature_set") == "lexical_12":
        expected = list(CANDIDATE_FEATURES)
    else:
        from phishguard_vn.brand_features import E2_FEATURES, FEATURE_SCHEMA_VERSION, load_reference
        if bundle.get("feature_set") != FEATURE_SCHEMA_VERSION:
            raise ValueError("Unsupported feature version")
        reference = bundle.get("brand_reference")
        if (reference is None or not reference.is_fully_verified
                or reference.sha256 != load_reference().sha256):
            raise ValueError("E2 reference differs from current verified reference")
        for filename in ("features.py", "url_parser.py", "brand_features.py"):
            source = (Path(__file__).parent / filename).read_bytes().replace(b"\r\n", b"\n")
            if hashlib.sha256(source).hexdigest() != bundle.get("extractor_source_sha256", {}).get(filename):
                raise ValueError("E2 extractor source changed")
        expected = list(E2_FEATURES)
    if bundle.get("feature_names") != expected:
        raise ValueError("Feature order differs from contract")
    name = model_name if model_name is not None else bundle["selected_model"]
    model = bundle["models"][name]
    if list(model.classes_) != [0, 1] or model.n_features_in_ != len(expected):
        raise ValueError("Model class/schema mismatch")
    if hasattr(model, "feature_names_in_") and list(model.feature_names_in_) != expected:
        raise ValueError("Fitted model feature order mismatch")
    kind = bundle["score_kinds"][name]
    if kind not in {"probability", "decision_function"}:
        raise ValueError("Unsupported score kind")
    if not callable(getattr(model, "predict_proba" if kind == "probability" else "decision_function", None)):
        raise ValueError("Model lacks its declared scoring method")
    return name


def _teacher_prediction(row: dict, lock: dict) -> dict:
    """Keep the released adapter's label/score/threshold; never use estimator.predict."""
    if (row.get("candidate_only") is not False or row.get("promoted") is not True
            or row.get("model_version") != lock["model_version"]
            or row.get("threshold") != lock["threshold"]
            or row.get("decision_rule") != lock["decision_rule"]):
        raise ValueError("Teacher response differs from release lock")
    return {key: row[key] for key in (
        "label", "score", "score_kind", "score_definition", "decision_rule", "threshold"
    )} | {"model": row["model_version"], "protocol": lock["operating_point_scope"]}


def _load_teacher(app: FastAPI, root: Path, bundle_path, model_name, expected_sha256):
    # The official loader owns runtime, dependency, source, reference and promotion
    # guards. Do not deserialize a candidate directly or silently use its v1 fallback.
    app.state.model_error = "artifact_incompatible"
    try:
        lock_path = root / "configs/teacher_lock.json"
        if not lock_path.is_file():
            app.state.model_error = "artifact_missing"
            return
        lock = json.loads(lock_path.read_text(encoding="utf-8"))
        if bundle_path or model_name:
            raise ValueError("Teacher artifact/model must come from release lock")
        path = root / lock["bundle"]["path"]
        if not path.is_file():
            app.state.model_error = "artifact_missing"
            return
        if expected_sha256 and expected_sha256.lower() != lock["bundle"]["sha256"]:
            raise ValueError("Configured SHA differs from official release")
        from phishguard_vn.teacher import load_teacher
        with warnings.catch_warnings():
            warnings.simplefilter("error", InconsistentVersionWarning)
            teacher = load_teacher(root)
        with threadpool_limits(limits=1):
            row = teacher.predict_one("https://example.com")
            PredictionResponse.model_validate(_teacher_prediction(row, lock))
        app.state.bundle = {"feature_set": row["preprocessing_version"],
                            "protocol": lock["operating_point_scope"]}
        app.state.model_name = lock["model_version"]
        app.state.artifact_sha256 = lock["bundle"]["sha256"]
        app.state.teacher = teacher
        app.state.teacher_lock = lock
        app.state.model_error = None
    except Exception:
        # Sanitized reason only; no local path, raw URL, exception or fallback.
        app.state.model_error = "artifact_incompatible"


def _load(app: FastAPI, bundle_path, bundle_format, model_name, expected_sha256, teacher_root):
    app.state.bundle = None
    app.state.model_name = None
    app.state.artifact_sha256 = None
    app.state.model_error = "not_configured"
    app.state.teacher = None
    if bundle_format == "teacher":
        _load_teacher(app, Path(teacher_root), bundle_path, model_name, expected_sha256)
        return
    if not bundle_path:
        return
    path = Path(bundle_path)
    if not path.is_file():
        app.state.model_error = "artifact_missing"
        return
    try:
        # Hash and load the same opened file. This is a trusted local admin artifact,
        # never a filename/URL supplied by an API caller.
        with path.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
            if expected_sha256 and digest != expected_sha256.lower():
                app.state.model_error = "artifact_incompatible"
                return
            stream.seek(0)
            with warnings.catch_warnings():
                warnings.simplefilter("error", InconsistentVersionWarning)
                bundle = joblib.load(stream)
    except Exception:
        app.state.model_error = "artifact_load_failed"
        return
    try:
        if bundle_format == "week5_e1_audit":
            bundle = _adapt_e1_cache(bundle)
        elif bundle_format != "v2":
            raise ValueError("Unsupported bundle format")
        name = _validate_bundle(bundle, model_name)
        with threadpool_limits(limits=1):
            PredictionResponse.model_validate(predict_url("https://example.com", bundle, name))
    except Exception:
        app.state.model_error = "artifact_incompatible"
        return
    app.state.bundle = bundle
    app.state.model_name = name
    app.state.artifact_sha256 = digest
    app.state.model_error = None


def create_app(*, bundle_path: str | Path | None = None, bundle_format: str = "v2",
               model_name: str | None = None, expected_sha256: str | None = None,
               teacher_root: str | Path = Path(__file__).resolve().parents[2],
               cors_origins: tuple[str, ...] | list[str] = (),
               similar_cases_path: Path = CORPUS_PATH,
               experimental_brand_warning: bool = False) -> FastAPI:
    """Explicit factory for TestClient; module-level app below reads environment."""
    origins = [origin.strip().rstrip("/") for origin in cors_origins if origin.strip()]
    for origin in origins:
        parts = urlsplit(origin)
        if (parts.scheme not in {"http", "https"} or not parts.hostname or parts.path
                or parts.query or parts.fragment or parts.username or "*" in origin):
            raise ValueError("CORS requires explicit HTTP(S) origins without paths/wildcards")

    prediction_slot = BoundedSemaphore(1)

    @asynccontextmanager
    async def lifespan(app):
        try:
            app.state.similar_cases = SimilarCasesIndex.load(similar_cases_path)
        except (OSError, TypeError, ValueError):
            app.state.similar_cases = None
        _load(app, bundle_path, bundle_format, model_name, expected_sha256, teacher_root)
        app.state.inspection_catalog_ready = active_catalog() is not None
        app.state.inspection_v3 = active_catalog_v3()
        yield
        app.state.bundle = None
        app.state.teacher = None

    app = FastAPI(title="PhishGuardVN API", version="1.0.0", lifespan=lifespan,
                  description="Offline URL classification; benign is not a safety guarantee.")
    app.add_middleware(LimitPostBody)

    @app.middleware("http")
    async def safe_exception_boundary(request, call_next):
        try:
            response = await call_next(request)
        except Exception:
            # No exception text, request body or raw URL in logs/responses.
            response = error(500, "INTERNAL_ERROR", "Lỗi máy chủ ngoài dự kiến.", "internal_error")
        if request.method == "POST" or request.scope["path"] in {"/health", "/ready"}:
            response.headers["Cache-Control"] = "no-store"
        return response

    @app.exception_handler(RequestValidationError)
    async def invalid_request(request, exc):
        reason = "invalid_json" if any(e["type"] == "json_invalid" for e in exc.errors()) else "schema_validation"
        message = ("Kiểm tra từ khóa, bộ lọc danh mục và số trang."
                   if request.scope["path"] == "/brand-directory" else
                   "Body phải gồm duy nhất url là chuỗi 1–4096 ký tự, không chỉ khoảng trắng.")
        return error(422, "INVALID_REQUEST", message, reason)

    @app.exception_handler(HTTPException)
    async def http_error(request, exc):
        codes = {404: ("NOT_FOUND", "Không tìm thấy endpoint.", "not_found"),
                 405: ("METHOD_NOT_ALLOWED", "HTTP method không được hỗ trợ.", "method_not_allowed")}
        return error(exc.status_code, *codes.get(exc.status_code, ("HTTP_ERROR", "Yêu cầu không được hỗ trợ.", "http_error")),
                     headers=exc.headers)

    @app.get("/health", response_model=HealthResponse)
    def health():
        bundle = app.state.bundle
        return {"status": "ok" if bundle is not None else "degraded", "model_ready": bundle is not None,
                "model": app.state.model_name, "feature_set": bundle["feature_set"] if bundle else None,
                "protocol": bundle["protocol"] if bundle else None,
                "artifact_sha256": app.state.artifact_sha256, "model_error": app.state.model_error}

    @app.get("/ready", status_code=204, response_class=Response,
             responses={503: {"description": "A required demo resource is unavailable"}})
    def readiness():
        ready = (app.state.teacher is not None and app.state.inspection_catalog_ready
                 and app.state.inspection_v3 is not None and app.state.similar_cases is not None)
        return Response(status_code=204 if ready else 503)

    @app.post("/predict", response_model=PredictionResponse, response_model_exclude_none=True,
              responses={status: {"model": ErrorResponse} for status in (408, 413, 422, 429, 503, 500)})
    def predict(payload: PredictRequest, assessment: Literal["v1"] | None = None):
        url, failure = _validated_url(payload.url)
        if failure is not None:
            return failure
        if app.state.bundle is None:
            return error(503, "MODEL_UNAVAILABLE", "Model chưa sẵn sàng. Vui lòng liên hệ người vận hành.", app.state.model_error)
        if not prediction_slot.acquire(blocking=False):
            return busy()
        try:
            with threadpool_limits(limits=1):
                result = (_teacher_prediction(app.state.teacher.predict_one(url), app.state.teacher_lock)
                          if app.state.teacher is not None else
                          predict_url(url, app.state.bundle, app.state.model_name))
            prediction = PredictionResponse.model_validate(result)
        except Exception:
            return error(500, "INFERENCE_FAILED", "Không thể thực hiện suy luận.", "prediction_failed")
        finally:
            prediction_slot.release()

        if assessment == "v1":
            hostname = parse_product_url(url).hostname
            model = None
            if app.state.teacher is not None and prediction.threshold is not None:
                model = ModelSignal(prediction.model, prediction.label == "phishing",
                                    prediction.score, prediction.threshold)
            inspection = None
            if app.state.inspection_v3 is not None:
                try:
                    inspection = InspectionSignal.from_web(inspect_url_v3(url, app.state.inspection_v3))
                except Exception:
                    # An inspection failure can coexist with a valid model prediction.
                    pass
            try:
                risk = assess_risk(model, inspection, hostname=hostname,
                                   experimental_brand=experimental_brand_warning)
                prediction.risk = RiskResponse.model_validate(risk)
            except Exception:
                return error(503, "ASSESSMENT_UNAVAILABLE", "Chưa thể đánh giá đầy đủ.", "risk_policy_failed")
        return prediction

    @app.post("/inspect", response_model=InspectionResponse, response_model_exclude_none=True,
              responses={status: {"model": ErrorResponse} for status in (408, 413, 422, 429, 503)})
    def inspect(payload: PredictRequest):
        url, failure = _validated_url(payload.url)
        if failure is not None:
            return failure
        try:
            return InspectionResponse.model_validate(inspect_with_catalog(url))
        except Exception:
            return error(503, "INSPECTION_UNAVAILABLE", "Chưa thể phân tích quy tắc URL. Vui lòng thử lại.", "reference_unavailable")

    @app.post("/inspect/v3", response_model=InspectionV3Response,
              responses={status: {"model": ErrorResponse} for status in (408, 413, 422, 429, 503)})
    def inspect_v3(payload: PredictRequest):
        url, failure = _validated_url(payload.url)
        if failure is not None:
            return failure
        index = app.state.inspection_v3
        if index is None:
            return error(503, "INSPECTION_UNAVAILABLE", "Danh mục thương hiệu v3 chưa sẵn sàng.", "reference_unavailable")
        try:
            return inspect_url_v3(url, index)
        except ValueError:
            return error(422, "INVALID_URL", "URL không hợp lệ để đọc cấu trúc.", "invalid_url")

    @app.post("/brand-directory", responses={status: {"model": ErrorResponse} for status in (408, 413, 422, 429, 503)})
    def brand_directory(payload: BrandDirectoryRequest):
        index = app.state.inspection_v3
        if index is None:
            return error(503, "INSPECTION_UNAVAILABLE", "Danh mục thương hiệu v3 chưa sẵn sàng.", "reference_unavailable")
        return index.directory(payload.query, payload.category, payload.vietnam_scope, payload.page)

    @app.post("/similar-cases", response_model=SimilarCasesResponse,
              responses={status: {"model": ErrorResponse} for status in (408, 413, 422, 429, 503)})
    def similar_cases(payload: PredictRequest):
        url, failure = _validated_url(payload.url)
        if failure is not None:
            return failure
        index = app.state.similar_cases
        if index is None:
            return error(503, "SIMILAR_CASES_UNAVAILABLE",
                         "Danh mục ca phishing chưa sẵn sàng.", "catalogue_unavailable")
        cases = index.search(url)
        return {"status": "ok" if cases else "empty", "cases": cases}

    # Outermost middleware also attaches CORS headers to sanitized error responses.
    app.add_middleware(CORSMiddleware, allow_origins=origins, allow_credentials=False,
                       allow_methods=["GET", "POST"], allow_headers=["Content-Type", "Accept"])
    return app


app = create_app(bundle_path=os.getenv("PHISHGUARD_MODEL_BUNDLE"),
                 bundle_format=os.getenv("PHISHGUARD_BUNDLE_FORMAT", "v2"),
                 model_name=os.getenv("PHISHGUARD_MODEL_NAME") or None,
                 expected_sha256=os.getenv("PHISHGUARD_MODEL_SHA256") or None,
                 teacher_root=os.getenv("PHISHGUARD_TEACHER_ROOT") or Path(__file__).resolve().parents[2],
                 cors_origins=os.getenv("PHISHGUARD_CORS_ORIGINS", "").split(","),
                 experimental_brand_warning=os.getenv("PHISHGUARD_EXPERIMENTAL_BRAND_WARNING") == "1")
