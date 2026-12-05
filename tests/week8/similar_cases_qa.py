"""QA độc lập cho PR #41; chạy trực tiếp với source backend đã bàn giao."""
import json
import socket

import pytest
from fastapi.testclient import TestClient
from phishguard_vn.api import create_app


@pytest.fixture
def small_catalogue(tmp_path):
    records = [
        {"case_id": "fixture-001", "hostname": "customer-support-1.example.org", "scheme": "https", "source": "feed_a"},
        {"case_id": "fixture-002", "hostname": "customer-support-2.example.org", "scheme": "https", "source": "feed_b"},
    ]
    path = tmp_path / "catalogue.json"
    path.write_text(json.dumps({"schema": "similar-cases-host-v1", "cases": records}), encoding="utf-8")
    return path


def test_less_than_five_cases_return_source_and_highlights(small_catalogue):
    with TestClient(create_app(similar_cases_path=small_catalogue)) as client:
        response = client.post("/similar-cases", json={"url": "https://customer-support-0.example.org/Path?x=1"})
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok" and len(body["cases"]) == 2
    assert {x["case_id"]: x["source"] for x in body["cases"]} == {"fixture-001": "feed_a", "fixture-002": "feed_b"}
    for row in body["cases"]:
        text = row["display_url"]
        assert text.startswith("hxxps://") and "[.]" in text
        assert "/Path" not in text and "?" not in text
        assert 0.4 <= row["cosine_similarity"] <= 1
        previous_end = 0
        for span in row["highlights"]:
            assert previous_end <= span["start"] < span["end"] <= len(text)
            assert text[span["start"]:span["end"]]
            previous_end = span["end"]
        assert row["highlights"]
    assert not {"label", "score", "threshold"} & body.keys()


def test_same_hostname_path_scheme_and_case_do_not_change_results(small_catalogue):
    variants = ["customer-support-0.example.org", "HTTP://CUSTOMER-SUPPORT-0.EXAMPLE.ORG/changed?x=1#frag"]
    with TestClient(create_app(similar_cases_path=small_catalogue)) as client:
        results = [client.post("/similar-cases", json={"url": value}).json() for value in variants]
    assert results[0] == results[1] and results[0]["status"] == "ok"


@pytest.mark.parametrize("payload", [{}, {"url": ""}, {"url": "   "}, {"url": None}, {"url": "example.org", "extra": 1}, {"url": "http://example.org:99999"}, {"url": "ftp://example.org"}])
def test_invalid_payloads_are_rejected_without_echo(small_catalogue, payload):
    with TestClient(create_app(similar_cases_path=small_catalogue)) as client:
        response = client.post("/similar-cases", json=payload)
    assert response.status_code == 422
    assert response.json()["error"]["code"] in {"INVALID_REQUEST", "INVALID_URL"}
    if isinstance(payload.get("url"), str) and payload["url"].strip():
        assert payload["url"] not in response.text


@pytest.mark.parametrize("duplicate_field", ["case_id", "hostname"])
def test_duplicate_catalogue_rejected_without_leaking_path(small_catalogue, duplicate_field):
    data = json.loads(small_catalogue.read_text(encoding="utf-8"))
    data["cases"][1][duplicate_field] = data["cases"][0][duplicate_field]
    small_catalogue.write_text(json.dumps(data), encoding="utf-8")
    with TestClient(create_app(similar_cases_path=small_catalogue)) as client:
        response = client.post("/similar-cases", json={"url": "example.org"})
        inspection = client.post("/inspect", json={"url": "example.org"})
    assert response.status_code == 503
    assert response.json()["error"]["code"] == "SIMILAR_CASES_UNAVAILABLE"
    assert response.json()["error"]["reason"] == "catalogue_unavailable"
    assert str(small_catalogue) not in response.text
    assert inspection.status_code == 200


def test_empty_results_and_target_not_fetched(small_catalogue, monkeypatch):
    with TestClient(create_app(similar_cases_path=small_catalogue)) as client:
        def forbidden(*args, **kwargs):
            raise AssertionError("endpoint tried to access the network")
        monkeypatch.setattr(socket, "create_connection", forbidden)
        monkeypatch.setattr(socket, "getaddrinfo", forbidden)
        monkeypatch.setattr(socket.socket, "connect", forbidden)
        monkeypatch.setattr(socket.socket, "connect_ex", forbidden)
        response = client.post("/similar-cases", json={"url": "https://qzjxkvw.com/"})
    assert response.status_code == 200
    assert response.json() == {"status": "empty", "cases": []}


def test_missing_catalogue_validation_precedes_readiness(tmp_path):
    with TestClient(create_app(similar_cases_path=tmp_path / "not-found.json")) as client:
        invalid = client.post("/similar-cases", json={"url": "http://example.org:99999"})
        unavailable = client.post("/similar-cases", json={"url": "https://example.org"})
    assert invalid.status_code == 422
    assert unavailable.status_code == 503
    assert unavailable.json()["error"]["reason"] == "catalogue_unavailable"
