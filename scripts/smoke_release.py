"""Check a running release over HTTP with deterministic, offline URL-analysis inputs."""

import argparse
import json
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen


def smoke(base, origin):
    root = Path(__file__).resolve().parents[1]
    lock = json.loads((root / "configs/teacher_lock.json").read_text(encoding="utf-8"))
    catalog = json.loads((root / "src/phishguard_vn/resources/brand_catalog_v2.manifest.json")
                         .read_text(encoding="utf-8"))

    def request(path, *, payload=None, status=200, method=None, headers=None):
        data = None if payload is None else json.dumps({"url": payload}).encode()
        req = Request(base + path, data=data, headers=headers or {}, method=method)
        if data is not None:
            req.add_header("Content-Type", "application/json")
            if origin:
                req.add_header("Origin", origin)
        try:
            response = urlopen(req, timeout=15)
        except HTTPError as exc:
            response = exc
        with response:
            assert response.status == status, f"{path}: HTTP {response.status}, expected {status}"
            body = response.read()
            response_headers = response.headers
        if data is not None:
            assert response_headers.get_content_type() == "application/json", path
            assert response_headers["Cache-Control"] == "no-store", path
            if origin:
                assert response_headers["Access-Control-Allow-Origin"] == origin, path
        return body, response_headers

    health = json.loads(request("/health")[0])
    assert health["status"] == "ok" and health["model_ready"]
    assert health["model"] == lock["model_version"]
    assert health["artifact_sha256"] == lock["bundle"]["sha256"]
    assert request("/ready", status=204)[0] == b""
    assert request("/docs")[1].get_content_type() == "text/html"
    schema = json.loads(request("/openapi.json")[0])
    assert {"/health", "/ready", "/predict", "/inspect", "/similar-cases"} <= schema["paths"].keys()

    if origin:
        preflight = {"Origin": origin, "Access-Control-Request-Method": "POST",
                     "Access-Control-Request-Headers": "content-type"}
        allowed = request("/predict", method="OPTIONS", headers=preflight)[1]
        assert allowed["Access-Control-Allow-Origin"] == origin
        assert allowed.get("Access-Control-Allow-Credentials") is None
        preflight["Origin"] = "https://unlisted.example.org"
        denied = request("/predict", method="OPTIONS", headers=preflight, status=400)[1]
        assert denied.get("Access-Control-Allow-Origin") is None

    predictions = {}
    for label, url in [("benign", "https://www.vietcombank.com.vn/"),
                       ("phishing", "https://vietcombank-verify.example.net/login/secure?mode=demo")]:
        prediction = json.loads(request("/predict", payload=url)[0])
        assert prediction["label"] == label
        assert prediction["model"] == lock["model_version"]
        assert prediction["decision_rule"] == lock["decision_rule"]
        assert prediction["threshold"] == lock["threshold"]
        assert (prediction["score"] >= prediction["threshold"]) == (label == "phishing")
        predictions[label] = prediction["score"]

    invalid, _ = request("/predict", payload="https://example.com:bad/private-qa", status=422)
    assert json.loads(invalid)["error"]["reason"] == "invalid_port"
    assert b"private-qa" not in invalid

    inspection = json.loads(request("/inspect", payload="https://napas.com.vn/")[0])
    assert inspection["official_brand_ids"] == ["napas"]
    assert inspection["catalog_status"] == "expanded"
    assert inspection["catalog_version"] == catalog["version"]
    assert inspection["reference_sha256"] == catalog["catalog_sha256"]
    assert inspection["reference_brands"] == catalog["counts"]["combined"]["brands"]

    cases = json.loads(request("/similar-cases", payload="https://my.exness.example.org/")[0])
    assert cases["status"] == "ok" and 1 <= len(cases["cases"]) <= 5
    assert len({row["case_id"] for row in cases["cases"]}) == len(cases["cases"])
    for case in cases["cases"]:
        displayed = case["display_url"]
        assert displayed.startswith(("hxxp://", "hxxps://")) and "[.]" in displayed
        assert all(char not in displayed for char in "@?#")
        assert case["source"] == "tinnhiemmang" and 0 <= case["cosine_similarity"] <= 1
        end = 0
        for highlight in case["highlights"]:
            assert end <= highlight["start"] < highlight["end"] <= len(displayed)
            end = highlight["end"]
        assert end > 0
    assert json.loads(request("/similar-cases", payload="https://qzjxkvw.com/")[0]) == {
        "status": "empty", "cases": [],
    }
    return {"model": health["model"], "threshold": lock["threshold"], "scores": predictions,
            "catalog": inspection["catalog_version"], "catalog_sha256": inspection["reference_sha256"],
            "similar_case_ids": [row["case_id"] for row in cases["cases"]],
            "ready": True, "cors_checked": origin is not None}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base_url")
    parser.add_argument("--origin", help="Web origin allowed by the service")
    args = parser.parse_args()
    print(json.dumps(smoke(args.base_url.rstrip("/"), args.origin), indent=2))
