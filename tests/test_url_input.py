"""Defensive URL contract cases shared with Flutter and Chrome."""
import json
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from phishguard_vn import api
from phishguard_vn.url_input import parse_product_url


CASES = json.loads((Path(__file__).with_name("fixtures") / "url_input_cases.json").read_text(encoding="utf-8"))


def url_for(case):
    return case["url"] + "a" * case.get("append_a", 0)


@pytest.mark.parametrize("case", CASES, ids=lambda case: case["id"])
def test_product_hostname(case):
    url = url_for(case)
    parsed = parse_product_url(url)
    if case["hostname"] is None:
        assert not parsed.is_valid
    else:
        assert parsed.is_valid, parsed.error_reason
        assert parsed.hostname == case["hostname"]
        assert parsed.raw_url == url


def test_api_applies_url_contract_before_accessing_resources():
    with TestClient(api.create_app()) as client:
        for case in CASES:
            if case["hostname"] is not None:
                continue
            for endpoint in ("/predict", "/inspect", "/inspect/v3", "/similar-cases"):
                response = client.post(endpoint, json={"url": url_for(case)})
                assert response.status_code == 422, (case["id"], endpoint)
                assert response.json()["error"]["code"] in {"INVALID_REQUEST", "INVALID_URL"}
                assert response.headers["cache-control"] == "no-store"


@pytest.mark.parametrize("resource", ["teacher", "v2", "v3", "similar_cases"], scope="module")
def test_ready_requires_all_release_resources(resource, tmp_path, monkeypatch):
    root = Path(__file__).resolve().parents[1]
    config = {"bundle_format": "teacher", "teacher_root": root}
    with TestClient(api.create_app(**config)) as client:
        assert client.get("/ready").status_code == 204

    if resource == "teacher":
        config["teacher_root"] = tmp_path
    elif resource == "similar_cases":
        corrupt = tmp_path / "similar_cases.json"
        corrupt.write_text("{", encoding="utf-8")
        config["similar_cases_path"] = corrupt
    else:
        name = "active_catalog" if resource == "v2" else "active_catalog_v3"
        monkeypatch.setattr(api, name, lambda: None)
    with TestClient(api.create_app(**config)) as client:
        assert client.get("/ready").status_code == 503
        if resource == "v3":
            assert client.post("/inspect/v3", json={"url": "https://example.org/"}).status_code == 503
            assert client.post("/brand-directory", json={}).status_code == 503
            assert client.post("/inspect", json={"url": "https://example.org/"}).status_code == 200
