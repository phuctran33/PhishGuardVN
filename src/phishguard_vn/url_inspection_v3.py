"""Brand evidence inferred from URL strings. No model calls or network I/O."""
from __future__ import annotations

import unicodedata
from urllib.parse import parse_qsl, unquote

from phishguard_vn.inspection_catalog import _PRIVATE_PSL, decoded_dns, words
from phishguard_vn.inspection_catalog_v3 import (
    Alias, CATALOG_VERSION, ENGINE_VERSION, CatalogV3, edit_budget,
)
from phishguard_vn.url_input import parse_product_url, product_split

MAX_FINDINGS = 16
MAX_EVIDENCE = 5
_CONTENT_ZONES = {"path", "query"}
_CUES = frozenset({
    "account", "bank", "billing", "brand", "car", "company", "dangnhap", "docs", "group", "help",
    "insurance", "login", "money", "news", "official", "partner", "partners", "pay", "payment",
    "press", "rides", "secure", "service", "signin", "support", "transport", "travel", "verify", "wallet",
})
# A single action word may attach to a unique, specific hostname alias.
_COMPOUND_CUES = ("account", "app", "booking", "help", "login", "payment",
                  "secure", "support", "ticket", "verify")
_KINDS = {
    "reference_domain_match": (0, "info", "Tên miền khớp mục tham chiếu trong danh mục."),
    "hostname_brand_mismatch": (1, "review", "Tên thương hiệu xuất hiện trong hostname của một domain khác."),
    "possible_lookalike": (2, "review", "Chuỗi hostname có ký tự hoặc cách viết gần giống tên tham chiếu."),
    "ambiguous_match": (3, "info", "Tên ngắn hoặc có nhiều nghĩa. Cần thêm ngữ cảnh để xác định."),
    "contextual_mention": (4, "info", "Tên thương hiệu xuất hiện trong nội dung của địa chỉ."),
}


def _osa(a: str, b: str) -> int:
    """Optimal String Alignment allows an adjacent transposition as one edit."""
    older = None
    previous = list(range(len(b) + 1))
    for i, first in enumerate(a, 1):
        current = [i]
        for j, second in enumerate(b, 1):
            value = min(current[-1] + 1, previous[j] + 1, previous[j - 1] + (first != second))
            if older is not None and j > 1 and first == b[j - 2] and a[i - 2] == second:
                value = min(value, older[j - 2] + 1)
            current.append(value)
        older, previous = previous, current
    return previous[-1]


def _occurrences(label: str, catalog: CatalogV3, content: bool):
    tokens = words(label[:384])[:24]
    cues = bool(_CUES.intersection(tokens))
    for start in range(len(tokens)):
        for end in range(min(len(tokens), start + 5), start, -1):
            key = "".join(tokens[start:end])
            matches = catalog.aliases.get(key, ())
            for alias in matches:
                if not alias.specific and content and not cues:
                    continue
                # Short names with extra words need an unambiguous phrase or
                # a local context term. This covers ordinary hyphenated phrases.
                if len(key) <= 4 and len(tokens) > end - start and not cues:
                    continue
                yield alias, len(matches) > 1 or not alias.specific


def _compound_aliases(label: str, catalog: CatalogV3):
    tokens = words(label)
    if len(tokens) != 1:
        return
    token = tokens[0]
    for cue in _COMPOUND_CUES:
        base = token.removeprefix(cue) if token.startswith(cue) else token.removesuffix(cue)
        if base == token or len(base) < 4:
            continue
        matches = catalog.aliases.get(base, ())
        if len(matches) == 1 and matches[0].specific:
            yield matches[0]


def _mapped_glyph(raw: str, decoded: str) -> bool:
    """Distinguish compatibility glyph folding from a composed Unicode spelling."""
    canonical = unicodedata.normalize("NFC", raw.lower())
    return not canonical.isascii() and canonical != decoded



def _near_matches(label: str, catalog: CatalogV3):
    # Restrict work to DNS label words, with an additional whole-label key to
    # account for word separator variation. Ordinary content is never fuzzy-matched.
    keys = set(words(label))
    keys.add("".join(words(label)))
    ascii_label = label.isascii()
    different_scripts = catalog.unicode.scripts(label)
    if not ascii_label or any(char.isdigit() for char in label):
        # Keep only actual Unicode/digit variants of specific unique reference
        # keys. An ordinary Latin spelling with accents remains a normal alias.
        lookalike = catalog.unicode.skeleton(label.lower().replace("-", ""))
        compact = "".join(words(label))
        for key in catalog.skeletons.get(lookalike, ()):
            if key != compact:
                for alias in catalog.aliases[key]:
                    yield alias, "unicode_skeleton", None, different_scripts
    if not ascii_label:
        return
    for value in sorted(keys):
        if value in catalog.aliases or len(value) < 4:
            continue
        for key in catalog.candidates(value):
            budget = edit_budget(len(key))
            if abs(len(value) - len(key)) > budget:
                continue
            distance = _osa(value, key)
            if 0 < distance <= budget:
                for alias in catalog.aliases[key]:
                    yield alias, "bounded_osa", distance, different_scripts


def inspect_url_v3(url: str, catalog: CatalogV3) -> dict:
    parsed = parse_product_url(url)
    if not parsed.is_valid or len(parsed.hostname) > 253:
        raise ValueError("Invalid URL for inspection")
    url = parsed.raw_url
    parts = product_split(url)
    host = parsed.hostname
    unicode_host = decoded_dns(host)
    site, tenant, provider = parsed.registrable_domain, None, None
    private_suffix = False
    host_zones = []
    raw_host = parts.hostname or ""
    if not parsed.is_ip:
        ext = _PRIVATE_PSL(host)
        private_suffix = ext.is_private
        if private_suffix:
            provider = ext.suffix
            site = tenant = ext.top_domain_under_public_suffix or None
        if site:
            raw_labels = raw_host.split(".")
            labels = host.split(".")
            boundary = len(labels) - len(site.split("."))
            host_zones = [
                ("subdomain" if i < boundary else "tenant" if tenant else "domain",
                 decoded_dns(labels[i]), raw_labels[i])
                for i in range(boundary + 1)
            ]

    ownership = set(catalog.owners.get(site or "", ()))
    if any(_mapped_glyph(raw, label) for _, label, raw in host_zones):
        ownership.clear()
    by_brand = {}
    observed_keys = set()

    def evidence(brand_id, kind, zone, rule, *, alias=None, observed=None, distance=None, scripts=None):
        key = (brand_id, kind, zone, rule)
        if key in observed_keys:
            return
        observed_keys.add(key)
        _, attention, explanation = _KINDS[kind]
        item = {
            "type": kind, "zone": zone, "rule_id": rule,
            "attention": attention, "explanation": explanation,
        }
        if alias is not None:
            item["alias"] = alias.label
        if observed is not None:
            item["observed"] = observed
        if distance is not None:
            item["distance"] = distance
        if scripts:
            item["scripts"] = scripts
        if zone in _CONTENT_ZONES:
            if relation := catalog.relationships.get((host, brand_id)):
                item["relationship_source"] = relation
        by_brand.setdefault(brand_id, []).append(item)

    for brand_id in sorted(ownership):
        evidence(brand_id, "reference_domain_match", "domain", "catalog_domain")
    for zone, label, raw_label in host_zones[:32]:
        direct = set()
        matches = tuple(_occurrences(label, catalog, False))
        for alias, ambiguous in matches:
            direct.add(alias.brand_id)
            if alias.brand_id in ownership:
                continue
            if not ambiguous and _mapped_glyph(raw_label, label):
                evidence(alias.brand_id, "possible_lookalike", zone, "uts46_alias",
                         alias=alias, observed=raw_label[:63], scripts=catalog.unicode.scripts(raw_label))
            else:
                kind = "ambiguous_match" if ambiguous else "hostname_brand_mismatch"
                evidence(alias.brand_id, kind, zone, "hostname_alias", alias=alias, observed=label[:63])
        if not matches:
            for alias in _compound_aliases(label, catalog):
                direct.add(alias.brand_id)
                if alias.brand_id not in ownership:
                    evidence(alias.brand_id, "hostname_brand_mismatch", zone, "hostname_alias_compound",
                             alias=alias, observed=label[:63])
        if direct:
            continue
        for alias, rule, distance, scripts in _near_matches(label, catalog):
            if alias.brand_id not in ownership:
                evidence(alias.brand_id, "possible_lookalike", zone, rule,
                         alias=alias, observed=label[:63], distance=distance, scripts=scripts)

    # Never put userinfo or fragments in the detector. Decode one level per
    # component, after splitting boundaries. Keep catalog terms in evidence only.
    for segment in parsed.path.split("/")[:33]:
        for alias, ambiguous in _occurrences(unquote(segment[:512]), catalog, True):
            evidence(alias.brand_id, "ambiguous_match" if ambiguous else "contextual_mention",
                     "path", "content_alias", alias=alias)
    for field in parsed.query.split("&")[:32]:
        for pair in parse_qsl(field[:512], keep_blank_values=True):
            for component in pair:
                for alias, ambiguous in _occurrences(component, catalog, True):
                    evidence(alias.brand_id, "ambiguous_match" if ambiguous else "contextual_mention",
                             "query", "content_alias", alias=alias)

    def ordered(items):
        specific_zones = {item["zone"] for item in items if item["type"] != "ambiguous_match"}
        return sorted(
            (item for item in items if item["type"] != "ambiguous_match" or item["zone"] not in specific_zones),
            key=lambda item: (_KINDS[item["type"]][0], item["zone"], item["rule_id"]),
        )

    grouped = sorted(by_brand.items(), key=lambda pair: (
        min(_KINDS[item["type"]][0] for item in pair[1]), pair[0],
    ))
    return {
        "scope": "rule_based_url_inspection_v3",
        "inspection_engine_version": ENGINE_VERSION,
        "catalog_version": CATALOG_VERSION,
        "catalog_sha256": catalog.sha256,
        "reference_brands": len(catalog.brands),
        "official_brand_ids": sorted(ownership),
        "status": "ok" if grouped else "no_identifiable_brand",
        "findings_truncated": len(grouped) > MAX_FINDINGS or any(len(items) > MAX_EVIDENCE for items in by_brand.values()),
        "findings": [
            {"brand_id": brand_id, "name": catalog.brands[brand_id].name,
             "reference_domains": catalog.brands[brand_id].domains,
             "evidence": ordered(items)[:MAX_EVIDENCE]}
            for brand_id, items in grouped[:MAX_FINDINGS]
        ],
        "anatomy": {
            "hostname": host, "unicode_hostname": unicode_host,
            "registrable_domain": parsed.registrable_domain, "subdomain": parsed.subdomain,
            "public_suffix": (parsed.registrable_domain.partition(".")[2] if parsed.registrable_domain else None),
            "site_domain": site, "tenant_domain": tenant, "provider_suffix": provider,
            "private_suffix": private_suffix, "is_ip": parsed.is_ip,
            "scheme": parts.scheme, "scheme_was_added": parsed.scheme_was_added,
            "port": parsed.port, "path_present": bool(parsed.path.strip("/")),
            "query_present": "?" in url.partition("#")[0],
            "fragment_present": "#" in url, "userinfo_present": "@" in parts.netloc,
            "script_groups": catalog.unicode.scripts(unicode_host),
        },
        "limitations": [
            "Reference matches describe catalog evidence. Verify the sender before opening a URL.",
            "Hostname similarity is a review signal. Teacher produces the separate ML verdict.",
            "Private suffixes identify site boundaries. The tenant label does not prove brand ownership.",
        ],
    }
