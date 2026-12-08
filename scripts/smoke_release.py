"""Check a running release over HTTP with deterministic, offline URL-analysis inputs."""

import argparse
import json
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen


def smoke(base, origin, *, inspection_v3=False):
    root = Path(__file__).resolve().parents[1]
    lock = json.loads((root / "configs/teacher_lock.json").read_text(encoding="utf-8"))
    catalog = json.loads((root / "src/phishguard_vn/resources/brand_catalog_v2.manifest.json")
                         .read_text(encoding="utf-8"))

    def request(path, *, payload=None, status=200, method=None, headers=None):
        if isinstance(payload, str):
            payload = {"url": payload}
        data = None if payload is None else json.dumps(payload).encode()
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
    assert json.loads(invalid)["error"]["reason"] == "invalid_port_or_hostname"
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
    result = {"model": health["model"], "threshold": lock["threshold"], "scores": predictions,
              "catalog": inspection["catalog_version"], "catalog_sha256": inspection["reference_sha256"],
              "similar_case_ids": [row["case_id"] for row in cases["cases"]],
              "ready": True, "cors_checked": origin is not None}
    if inspection_v3:
        assert {"/inspect/v3", "/brand-directory"} <= schema["paths"].keys()
        v3_manifest = json.loads((root / "src/phishguard_vn/resources/brand_catalog_v3.manifest.json")
                                 .read_text(encoding="utf-8"))
        assessed = json.loads(request("/predict?assessment=v1", payload="https://www.vietcombank.com.vn/")[0])
        assert assessed["score"] == predictions["benign"]
        assert assessed["risk"]["policy_version"] == "url-risk-v1"
        assert assessed["risk"]["inspection_complete"]
        assert assessed["risk"]["risk_level"] == "no_clear_signal"
        partial_url = "https://example.org/" + "a" * 513
        partial = json.loads(request("/predict?assessment=v1", payload=partial_url)[0])["risk"]
        assert partial["risk_level"] in {"inconclusive", "high_risk"}
        assert partial["inspection_complete"] is False
        assert partial["scope_limits"] == ["component_length"]
        rejected, _ = request("/inspect/v3", payload="https://reader@example.org/", status=422)
        assert json.loads(rejected)["error"]["reason"] == "invalid_authority"
        raw, _ = request("/inspect/v3", payload=("https://napas.example.org/"
                                                 "qa-private-path?session=qa-private-query#qa-fragment"))
        assert all(marker not in raw for marker in (b"qa-private-path", b"qa-private-query", b"qa-fragment"))
        inspected = json.loads(raw)
        assert inspected["catalog_version"] == v3_manifest["version"]
        assert inspected["findings"][0]["brand_id"] == "napas"
        assert inspected["findings"][0]["evidence"][0]["type"] == "hostname_brand_mismatch"
        assert all(inspected["anatomy"][field] for field in ("path_present", "query_present", "fragment_present"))
        assert not inspected["anatomy"]["userinfo_present"]
        assert inspected["inspection_engine_version"] == v3_manifest["engine_version"]
        public = json.loads(request("/inspect/v3", payload="https://napas.com.vn/")[0])
        assert public["official_brand_ids"] == ["napas"]
        tenant = json.loads(request("/inspect/v3", payload="https://napas.github.io/")[0])["anatomy"]
        assert tenant["tenant_domain"] == "napas.github.io" and tenant["private_suffix"]
        directory = json.loads(request("/brand-directory", payload={"query": "napas"})[0])
        assert directory["catalog_version"] == inspected["catalog_version"]
        assert directory["entries"][0]["brand_id"] == "napas"
        result["v3"] = {"engine": inspected["inspection_engine_version"], "catalog": inspected["catalog_version"],
                        "catalog_sha256": inspected["catalog_sha256"], "directory": True, "redaction": True}
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base_url")
    parser.add_argument("--origin", help="Web origin allowed by the service")
    parser.add_argument("--inspection-v3", action="store_true", help="Check v3 inspection and directory")
    args = parser.parse_args()
    print(json.dumps(smoke(args.base_url.rstrip("/"), args.origin, inspection_v3=args.inspection_v3), indent=2))
