import json
import shutil
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from phishguard_vn.api import create_app
from phishguard_vn.inspection_catalog_v3 import (
    ALIAS_PATH, MANIFEST_PATH, MAX_CANDIDATES, RESOURCE_DIR, load_catalog_v3,
)
from phishguard_vn.url_inspection_v3 import MAX_EVIDENCE, MAX_FINDINGS, inspect_url_v3


@pytest.fixture(scope="module")
def catalog():
    return load_catalog_v3()


def signals(result):
    return {(group["brand_id"], hit["type"], hit["zone"])
            for group in result["findings"] for hit in group["evidence"]}


def test_scoped_ownership_and_cross_brand_context(catalog):
    result = inspect_url_v3("https://support.google.com/youtube/", catalog)
    assert result["official_brand_ids"] == ["google"]
    assert ("google_youtube", "contextual_mention", "path") in signals(result)
    hits = next(group["evidence"] for group in result["findings"] if group["brand_id"] == "google_youtube")
    assert hits[0]["relationship_source"] == "https://support.google.com/youtube/"
    result = inspect_url_v3("https://paypal.google.com/", catalog)
    assert ("paypal", "hostname_brand_mismatch", "subdomain") in signals(result)
    assert "relationship_source" not in json.dumps(result)


@pytest.mark.parametrize("url", [
    "https://example.com/sport/tiki-taka", "https://example.com/fruits/apple-pie",
    "https://example.com/bao/minh", "https://example.net/?key=viet&other=namairlines",
    "https://bücher.de/",
])
def test_ordinary_names_and_zone_boundaries(catalog, url):
    assert inspect_url_v3(url, catalog)["findings"] == []


def test_alias_transposition_and_unicode(catalog):
    alias = inspect_url_v3("https://example.org/a/b%E1%BA%A3o-minh", catalog)
    assert ("bao_minh", "contextual_mention", "path") in signals(alias)
    typo = inspect_url_v3("https://npaas.example.com/", catalog)
    assert ("napas", "possible_lookalike", "subdomain") in signals(typo)
    assert any(hit.get("distance") == 1 for group in typo["findings"] for hit in group["evidence"])
    confusable = inspect_url_v3("https://nаpas.example.com/", catalog)
    assert ("napas", "possible_lookalike", "subdomain") in signals(confusable)
    assert "xn--" in confusable["anatomy"]["hostname"]
    assert confusable["anatomy"]["script_groups"] == ["Cyrillic", "Latin"]
    assert ("apple", "ambiguous_match", "subdomain") in signals(
        inspect_url_v3("https://apple.example.net/", catalog)
    )


def test_private_suffix_does_not_claim_platform_or_tenant(catalog):
    result = inspect_url_v3("https://foo.napas.github.io:443/demo", catalog)
    anatomy = result["anatomy"]
    assert anatomy["registrable_domain"] == "github.io"
    assert anatomy["tenant_domain"] == "napas.github.io"
    assert anatomy["provider_suffix"] == "github.io"
    assert anatomy["port"] == 443
    assert result["official_brand_ids"] == []
    assert ("napas", "hostname_brand_mismatch", "tenant") in signals(result)


def test_redacted_anatomy_and_bounded_evidence(catalog):
    text = "https://example.com/opaque-path?session=opaque-value&n=napas#opaque-frag"
    result = inspect_url_v3(text, catalog)
    wire = json.dumps(result)
    for private in ("opaque-path", "opaque-value", "opaque-frag"):
        assert private not in wire
    assert ("napas", "contextual_mention", "query") in signals(result)
    assert all(result["anatomy"][f"{name}_present"] for name in ("path", "query", "fragment"))
    payload = "https://example.org/?" + "&".join(f"tag={alias}" for alias in list(catalog.aliases)[:40])
    matches = inspect_url_v3(payload, catalog)["findings"]
    assert len(matches) <= MAX_FINDINGS
    assert all(len(group["evidence"]) <= MAX_EVIDENCE for group in matches)
    assert len(catalog.candidates("internationalbank")) <= MAX_CANDIDATES


def test_directory_sources_and_accent_folding(catalog):
    first = catalog.directory("bao minh", "insurance", "", 1)
    second = catalog.directory("BẢO MINH", "insurance", "", 1)
    assert first == second
    result = next(entry for entry in first["entries"] if entry["brand_id"] == "bao_minh")
    assert result["sources"][0]["source_url"] == "https://www.baominh.com.vn/"
    assert result["sources"][0]["verified_at"]
    index = catalog.directory("", "", "vietnamese", 1)
    assert len(index["entries"]) == index["page_size"]
    assert all(entry["vietnam_scope"] == "vietnamese" for entry in index["entries"])
    assert catalog.stats["brands_with_aliases"] > 225


def test_catalog_checksum_failure(tmp_path):
    manifest = json.loads((RESOURCE_DIR / MANIFEST_PATH).read_text())
    for name in {MANIFEST_PATH, *manifest["assets"]}:
        shutil.copy(RESOURCE_DIR / name, tmp_path / name)
    (tmp_path / ALIAS_PATH).write_text("corrupted")
    with pytest.raises(ValueError, match="integrity"):
        load_catalog_v3(tmp_path)
    (tmp_path / ALIAS_PATH).unlink()
    with pytest.raises(FileNotFoundError):
        load_catalog_v3(tmp_path)


def test_api_versioning_bounds_and_degraded_response(monkeypatch):
    with TestClient(create_app(cors_origins=["https://web.example.org"])) as client:
        response = client.post("/inspect/v3", json={"url": "https://example.com/?token=private-value"},
                               headers={"Origin": "https://web.example.org"})
        assert response.status_code == 200
        assert response.headers["access-control-allow-origin"] == "https://web.example.org"
        assert response.headers["cache-control"] == "no-store"
        assert response.json()["inspection_engine_version"] == "brand-inspection-v3.2.0"
        assert response.json()["inspection_complete"]
        assert response.json()["scope_limits"] == []
        assert "private-value" not in response.text
        assert client.post("/brand-directory", json={"page": 999}).status_code == 422
        assert client.post("/inspect/v3", json={"url": "ftp://example.org"}).status_code == 422
        assert client.post("/inspect/v3", content=b"x" * 80_000).status_code == 413
        legacy = client.post("/inspect", json={"url": "https://napas.com.vn/"})
        assert legacy.json()["scope"] == "rule_based_url_inspection"
        assert legacy.json()["catalog_version"] == "brand-catalog-v2"
    monkeypatch.setattr("phishguard_vn.api.active_catalog_v3", lambda: None)
    with TestClient(create_app()) as client:
        assert client.post("/inspect/v3", json={"url": "https://example.org/"}).status_code == 503
        assert client.post("/brand-directory", json={}).status_code == 503
        assert client.post("/inspect", json={"url": "https://napas.com.vn/"}).status_code == 200


PRODUCT_REVIEW = json.loads((Path(__file__).with_name("fixtures") / "brand_product_review.json")
                            .read_text(encoding="utf-8"))


@pytest.mark.parametrize("case", PRODUCT_REVIEW, ids=lambda case: case["host"])
def test_product_catalog_review(catalog, case):
    result = inspect_url_v3("https://" + case["host"], catalog)
    if case["brand"] is None:
        assert result["findings"] == []
        return
    [finding] = [item for item in result["findings"] if item["brand_id"] == case["brand"]]
    assert any(hit["type"] == case["type"] for hit in finding["evidence"])
    if "name" in case:
        assert result["official_brand_ids"] == [case["brand"]]
        assert finding["name"] == case["name"]
        assert catalog.brands[case["brand"]].provenance[0][1].startswith("https://www." + case["host"][4:])


def test_unicode_compatibility_mapping_uses_glyph_evidence(catalog):
    result = inspect_url_v3("https://paypaⅼ.example.org/", catalog)
    assert result["anatomy"]["hostname"] == "paypal.example.org"
    assert ("paypal", "possible_lookalike", "subdomain") in signals(result)
    assert not result["official_brand_ids"]


QUALITY_CASES = json.loads((Path(__file__).with_name("fixtures") / "brand_quality_cases.json")
                           .read_text(encoding="utf-8"))


@pytest.mark.parametrize("case", QUALITY_CASES, ids=lambda case: case["id"])
def test_brand_quality_fixture(catalog, case):
    result = inspect_url_v3(case["url"], catalog)
    assert signals(result) == {tuple(signal) for signal in case["expected"]}
    assert result["credential_brand_ids"] == case["credential_brands"]
    assert result["scope_limits"] == case["scope_limits"]
    assert result["inspection_complete"] is (not case["scope_limits"])


def test_scan_limit_and_output_limit_are_distinct(catalog):
    fields = "&".join(f"x={key}" for key in list(catalog.aliases)[:30])
    complete = inspect_url_v3(f"https://example.org/?{fields}", catalog)
    assert complete["inspection_complete"]
    assert complete["findings_truncated"]
    incomplete = inspect_url_v3("https://example.org/" + "x" * 513, catalog)
    assert incomplete["scope_limits"] == ["component_length"]
    assert not incomplete["findings_truncated"]
