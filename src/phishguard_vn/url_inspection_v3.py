"""Brand evidence inferred from URL strings. No model calls or network I/O."""
from __future__ import annotations

import re
import unicodedata
from urllib.parse import parse_qsl, unquote

from phishguard_vn.inspection_catalog import _PRIVATE_PSL, decoded_dns, words
from phishguard_vn.inspection_catalog_v3 import (
    CATALOG_VERSION, ENGINE_VERSION, MAX_CANDIDATES, CatalogV3, edit_budget,
)
from phishguard_vn.url_input import parse_product_url, product_split

MAX_FINDINGS = 16
MAX_EVIDENCE = 5
MAX_HOST_LABELS = 32
MAX_PATH_SEGMENTS = 32
MAX_QUERY_FIELDS = 32
MAX_COMPONENT_LENGTH = 384
MAX_ENCODED_COMPONENT_LENGTH = 512
MAX_TOKENS = 24
_CONTENT_ZONES = {"path", "query"}
_CUES = frozenset({
    "account", "bank", "billing", "brand", "car", "company", "dangnhap", "docs", "group", "help",
    "insurance", "login", "money", "news", "official", "partner", "partners", "pay", "payment",
    "press", "rides", "secure", "service", "signin", "support", "transport", "travel", "verify", "wallet",
})
# Each removed affix must be a complete context word. At most four affixes
# can attach on either side combined, with at least four characters left.
_COMPOUND_CUES = ("account", "app", "booking", "dangnhap", "help", "login", "otp",
                  "payment", "secure", "signin", "support", "ticket", "verify", "xacminh")
_CREDENTIAL_CUES = frozenset({"account", "dangnhap", "login", "otp", "signin", "verify", "xacminh"})
_COMPOUND_LIMIT = 4
_BAD_ESCAPE = re.compile(r"%(?![0-9a-fA-F]{2})")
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


def _occurrences(tokens: tuple[str, ...], catalog: CatalogV3, content: bool):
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


def _compound_parts(token: str) -> dict[str, bool]:
    """A candidate core and whether a recognized credential cue adjoins it."""
    frontier = {token: False}
    parts = {}
    for _ in range(_COMPOUND_LIMIT):
        next_parts = {}
        for value, credential in frontier.items():
            for cue in _COMPOUND_CUES:
                if len(value) - len(cue) < 4:
                    continue
                has_credential = credential or cue in _CREDENTIAL_CUES
                if value.startswith(cue):
                    base = value[len(cue):]
                    next_parts[base] = next_parts.get(base, False) or has_credential
                if value.endswith(cue):
                    base = value[:-len(cue)]
                    next_parts[base] = next_parts.get(base, False) or has_credential
        if not next_parts:
            break
        for base, credential in next_parts.items():
            parts[base] = parts.get(base, False) or credential
        frontier = next_parts
    return parts


def _mapped_glyph(raw: str, decoded: str) -> bool:
    """Distinguish compatibility glyph folding from a composed Unicode spelling."""
    canonical = unicodedata.normalize("NFC", raw.lower())
    return not canonical.isascii() and canonical != decoded



def _near_matches(value: str, catalog: CatalogV3, limits: set[str]):
    ascii_value = value.isascii()
    key_value = "".join(words(value))
    if not ascii_value or any(char.isdigit() for char in value):
        lookalike = catalog.unicode.skeleton(value.lower())
        for key in catalog.skeletons.get(lookalike, ()):
            if key != key_value:
                for alias in catalog.aliases[key]:
                    yield alias, "unicode_skeleton", None
    if not ascii_value or key_value in catalog.aliases or len(key_value) < 4:
        return
    candidates = catalog.candidates(key_value, limit=MAX_CANDIDATES + 1)
    if len(candidates) > MAX_CANDIDATES:
        limits.add("near_candidates")
    for key in candidates[:MAX_CANDIDATES]:
        budget = edit_budget(len(key))
        if abs(len(key_value) - len(key)) > budget:
            continue
        distance = _osa(key_value, key)
        if 0 < distance <= budget:
            for alias in catalog.aliases[key]:
                yield alias, "bounded_osa", distance


def _scan_tokens(text: str, limits: set[str]) -> tuple[str, ...]:
    if len(text) > MAX_COMPONENT_LENGTH:
        limits.add("component_length")
        return ()
    tokens = words(text)
    if len(tokens) > MAX_TOKENS:
        limits.add("component_tokens")
    return tokens[:MAX_TOKENS]


def _decode_content(value: str, limits: set[str], *, query: bool = False) -> tuple[str, ...]:
    if len(value) > MAX_ENCODED_COMPONENT_LENGTH:
        limits.add("component_length")
        return ()
    if _BAD_ESCAPE.search(value):
        limits.add("component_encoding")
        return ()
    try:
        if query:
            pairs = parse_qsl(value, keep_blank_values=True, errors="strict")
            return tuple(part for pair in pairs for part in pair)
        return (unquote(value, errors="strict"),)
    except UnicodeDecodeError:
        limits.add("component_encoding")
        return ()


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
    limits = set()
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
        elif not private_suffix:
            limits.add("unknown_site_boundary")

    ownership = set(catalog.owners.get(site or "", ()))
    if any(_mapped_glyph(raw, label) for _, label, raw in host_zones):
        ownership.clear()
    by_brand = {}
    observed_keys = set()
    credential_brands = set()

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
    if len(host_zones) > MAX_HOST_LABELS:
        limits.add("hostname_labels")
    for zone, label, raw_label in host_zones[:MAX_HOST_LABELS]:
        tokens = _scan_tokens(label, limits)
        credential = bool(_CREDENTIAL_CUES.intersection(tokens))
        actionable = zone in {"tenant", "domain"}
        direct = set()
        mapped = _mapped_glyph(raw_label, label)
        for alias, ambiguous in _occurrences(tokens, catalog, False):
            if not ambiguous:
                direct.add(alias.brand_id)
            if alias.brand_id in ownership:
                continue
            if not ambiguous and credential and actionable:
                credential_brands.add(alias.brand_id)
            if not ambiguous and mapped:
                evidence(alias.brand_id, "possible_lookalike", zone, "uts46_alias",
                         alias=alias, observed=raw_label[:63], scripts=catalog.unicode.scripts(raw_label))
            else:
                kind = "ambiguous_match" if ambiguous else "hostname_brand_mismatch"
                evidence(alias.brand_id, kind, zone, "hostname_alias", alias=alias, observed=label[:63])
        label_parts = label.split("-")[:MAX_TOKENS]
        near = {part: credential for part in label_parts if part and part not in _CUES}
        for part in tuple(near):
            for base, affix_credential in _compound_parts(part).items():
                sensitive = credential or affix_credential
                members = catalog.aliases.get("".join(words(base)), ())
                if len(members) != 1 or not members[0].specific or len(words(base)) != 1:
                    # Neutral affixes such as "app" can also be part of a
                    # company name. Approximate matching after stripping an
                    # affix requires local credential context.
                    if sensitive:
                        near[base] = True
                    continue
                alias = members[0]
                direct.add(alias.brand_id)
                if alias.brand_id not in ownership:
                    if sensitive and actionable:
                        credential_brands.add(alias.brand_id)
                    evidence(alias.brand_id, "hostname_brand_mismatch", zone, "hostname_alias_compound",
                             alias=alias, observed=label[:63])
        if not direct:
            near.setdefault(label.replace("-", ""), credential)
        for value in sorted(near):
            for alias, rule, distance in _near_matches(value, catalog, limits):
                if alias.brand_id in ownership or alias.brand_id in direct:
                    continue
                if rule == "unicode_skeleton" and near[value] and actionable:
                    credential_brands.add(alias.brand_id)
                evidence(alias.brand_id, "possible_lookalike", zone, rule, alias=alias,
                         observed=label[:63], distance=distance, scripts=catalog.unicode.scripts(label))

    # Never put userinfo or fragments in the detector. Decode one level per
    # component, after splitting boundaries. Keep catalog terms in evidence only.
    segments = [value for value in parsed.path.split("/") if value]
    fields = [value for value in parsed.query.split("&") if value]
    if len(segments) > MAX_PATH_SEGMENTS:
        limits.add("path_segments")
    if len(fields) > MAX_QUERY_FIELDS:
        limits.add("query_fields")
    for segment in segments[:MAX_PATH_SEGMENTS]:
        for value in _decode_content(segment, limits):
            for alias, ambiguous in _occurrences(_scan_tokens(value, limits), catalog, True):
                evidence(alias.brand_id, "ambiguous_match" if ambiguous else "contextual_mention",
                         "path", "content_alias", alias=alias)
    for field in fields[:MAX_QUERY_FIELDS]:
        for value in _decode_content(field, limits, query=True):
            for alias, ambiguous in _occurrences(_scan_tokens(value, limits), catalog, True):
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
        "inspection_complete": not limits,
        "scope_limits": sorted(limits),
        "credential_brand_ids": sorted(credential_brands)[:MAX_FINDINGS],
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
