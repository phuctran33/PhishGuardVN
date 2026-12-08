import hashlib
import json
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from phishguard_vn.api import create_app
from phishguard_vn.risk_policy import BRAND_CAPABILITIES, InspectionSignal, ModelSignal, assess_risk

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = json.loads((ROOT / "tests/fixtures/risk_policy_v1.json").read_text(encoding="utf-8"))


@pytest.mark.parametrize("case", FIXTURE["cases"], ids=lambda case: case["id"])
def test_shared_policy(case):
    registered = FIXTURE["models"].get(case["model"])
    model = (ModelSignal(registered["version"], case["phishing"], case["score"], registered["threshold"])
             if registered else None)
    mode = case["inspection"]
    inspection = (InspectionSignal("fixture", mode == "complete", BRAND_CAPABILITIES,
                                   tuple(case.get("brand_ids", ())),
                                   ("query_fields",) if mode == "partial" else ())
                  if mode != "unavailable" else None)
    risk = assess_risk(model, inspection, hostname="example.org", invalid_input=case.get("invalid", False),
                       experimental_brand=case.get("preview", False),
                       research_threshold=case.get("study_threshold"))
    assert risk["risk_level"] == case["expected_level"]
    assert risk["risk_reasons"] == case["expected_reasons"]
    assert risk["inspection_complete"] == case["expected_complete"]
    assert risk["brand_ids"] == case.get("brand_ids", [])
    assert risk["hostname"] == "example.org"
    assert risk["policy_version"].startswith("url-risk-v1")


def test_optional_assessment_preserves_teacher_and_bounds_scope(teacher_root):
    with TestClient(create_app(bundle_format="teacher", teacher_root=teacher_root)) as client:
        data = {"url": "https://example.org/?" + "&".join(f"{n}=private-data" for n in range(33))}
        baseline = client.post("/predict", json=data)
        assessed = client.post("/predict?assessment=v1", json=data)
        assert baseline.status_code == assessed.status_code == 200
        assert assessed.headers["cache-control"] == "no-store"
        assert "private-data" not in assessed.text
        response = assessed.json()
        risk = response.pop("risk")
        assert baseline.json() == response
        assert risk["hostname"] == "example.org"
        assert risk["model_version"] == response["model"]
        assert risk["scope_limits"] == ["query_fields"]
        assert risk["inspection_complete"] is False
        assert risk["risk_level"] == "inconclusive"


def test_missing_inspection_and_failure_remain_explicit(teacher_root, monkeypatch):
    monkeypatch.setattr("phishguard_vn.api.active_catalog_v3", lambda: None)
    with TestClient(create_app(bundle_format="teacher", teacher_root=teacher_root)) as client:
        assert client.get("/ready").status_code == 503
        ok = client.post("/predict?assessment=v1", json={"url": "https://example.org/"})
        assert ok.status_code == 200
        assert ok.json()["risk"]["risk_reasons"] == ["inspection_unavailable"]
        assert ok.json()["risk"]["capabilities"] == ["model"]
        monkeypatch.setattr("phishguard_vn.api.assess_risk", lambda *args, **kwargs: {})
        failure = client.post("/predict?assessment=v1", json={"url": "https://example.org/"})
        assert failure.status_code == 503
        assert failure.json()["error"]["code"] == "ASSESSMENT_UNAVAILABLE"


def test_tenant_review_only_becomes_caution_in_preview(teacher_root):
    payload = {"url": "https://secureloginpaypalverify.github.io/"}
    outputs = []
    for preview in (False, True):
        with TestClient(create_app(bundle_format="teacher", teacher_root=teacher_root,
                                   experimental_brand_warning=preview)) as client:
            response = client.post("/predict?assessment=v1", json=payload)
            assert response.status_code == 200
            outputs.append(response.json())
    normal, preview = outputs
    stable_risk, experimental_risk = normal.pop("risk"), preview.pop("risk")
    assert normal == preview and normal["label"] == "benign"
    assert stable_risk["risk_level"] == "inconclusive"
    assert experimental_risk["risk_level"] == "caution"
    assert experimental_risk["brand_ids"] == ["paypal"]
    assert experimental_risk["policy_version"] == "url-risk-v1+brand-preview"


def test_invalid_and_unavailable_model_are_http_errors():
    with TestClient(create_app()) as client:
        invalid = client.post("/predict?assessment=v1", json={"url": "ftp://example.org"})
        unavailable = client.post("/predict?assessment=v1", json={"url": "https://example.org/"})
        assert invalid.status_code == 422 and invalid.json()["error"]["code"] == "INVALID_URL"
        assert unavailable.status_code == 503
        assert unavailable.json()["error"]["code"] == "MODEL_UNAVAILABLE"


def test_frozen_product_and_official_test_hashes():
    digests = json.loads((ROOT / "tests/fixtures/frozen_detection_baseline.json").read_text(encoding="utf-8"))
    for file, expected in digests.items():
        data = (ROOT / file).read_bytes()
        if not file.endswith((".gz", ".joblib")):
            data = data.replace(b"\r\n", b"\n")
        assert hashlib.sha256(data).hexdigest() == expected, file
