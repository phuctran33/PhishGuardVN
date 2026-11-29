"""Kiểm bộ URL tổng hợp qua contract /inspect, không truy cập website đích."""
import hashlib
import json
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from phishguard_vn import api
from phishguard_vn.brand_features import load_reference

FIXTURE = json.loads((Path(__file__).parent / "fixtures/brand_cases.json").read_text(encoding="utf-8"))


@pytest.mark.parametrize("case", FIXTURE["cases"], ids=lambda case: case["id"])
def test_inspection_against_frozen_brand_cases(case):
    with TestClient(api.create_app()) as client:
        response = client.post("/inspect", json={"url": case["url"]})
    assert response.status_code == 200
    body = response.json()
    assert body["scope"] == "rule_based_url_inspection"
    assert body["hostname"] == case["host"]
    assert body["registrable_domain"] == case["domain"]
    assert body["official_brand_ids"] == case["official"]
    for key, expected in case["features"].items():
        assert body["features"][key] == expected
    assert not {"label", "score", "threshold", "model"} & body.keys()


def test_frozen_reference_identity():
    reference = Path(__import__("phishguard_vn").__file__).parent / "resources/brand_reference_v1.csv"
    assert hashlib.sha256(reference.read_bytes()).hexdigest() == FIXTURE["reference_sha256"]
    assert len(load_reference().brands) == 45
