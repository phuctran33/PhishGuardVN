"""Verified public reference data and bounded lookup indexes for inspection v3."""
from __future__ import annotations

from bisect import bisect_right
from collections import defaultdict
import csv
from dataclasses import dataclass
from datetime import date
from functools import lru_cache
import hashlib
import json
from pathlib import Path
from threading import Lock
import unicodedata

from phishguard_vn.brand_features import REFERENCE_PATH, STOPLIST, load_reference
from phishguard_vn.inspection_catalog import (
    CATALOG_PATH, VIETNAM_SCOPES, _source_hostname, load_catalog, words,
)

RESOURCE_DIR = REFERENCE_PATH.parent
CATALOG_VERSION = "brand-catalog-v3"
ENGINE_VERSION = "brand-inspection-v3.2.0"
ALIAS_PATH = "brand_aliases_v3.csv"
MANIFEST_PATH = "brand_catalog_v3.manifest.json"
CONFUSABLES_PATH = "inspection_confusables_16.txt"
SCRIPTS_PATH = "inspection_scripts_16.txt"
_ASSETS = {REFERENCE_PATH.name, CATALOG_PATH.name, ALIAS_PATH, CONFUSABLES_PATH, SCRIPTS_PATH}
_COMMON = STOPLIST | {"apple", "book", "box", "care", "free", "go", "grab", "home", "line",
                      "link", "market", "mobile", "next", "open", "prime", "secure", "time", "wise", "work"}
_LOOKALIKE_MIN = 5
_LOOKALIKE_MAX = 24
MAX_CANDIDATES = 40


@dataclass(frozen=True, slots=True)
class Alias:
    brand_id: str
    label: str
    specific: bool


@dataclass(frozen=True, slots=True)
class DirectoryBrand:
    brand_id: str
    name: str
    domains: tuple[str, ...]
    category: str
    scope: str
    provenance: tuple[tuple[str, str, str], ...]


def deletion_keys(word: str, distance: int) -> set[str]:
    keys = {word}
    for _ in range(distance):
        keys.update(value[:i] + value[i + 1:] for value in tuple(keys) for i in range(len(value)))
    return keys


def edit_budget(length: int) -> int:
    return 2 if length >= 10 else int(length >= _LOOKALIKE_MIN)


@dataclass(frozen=True, slots=True)
class UnicodeData:
    mapping: dict[int, str]
    ranges: tuple[tuple[int, int, str], ...]
    starts: tuple[int, ...]

    def skeleton(self, text: str) -> str:
        return unicodedata.normalize("NFD", unicodedata.normalize("NFD", text).translate(self.mapping))

    def scripts(self, text: str) -> list[str]:
        scripts = set()
        for ch in text:
            if not ch.isalpha():
                continue
            code = ord(ch)
            position = bisect_right(self.starts, code) - 1
            if position >= 0:
                _, end, script = self.ranges[position]
                if code <= end and script not in {"Common", "Inherited"}:
                    scripts.add(script)
        return sorted(scripts)


def _unicode_tables(directory: Path) -> UnicodeData:
    def records(name):
        with (directory / name).open(encoding="utf-8-sig") as stream:
            for line in stream:
                data = line.partition("#")[0].strip()
                if data:
                    yield [part.strip() for part in data.split(";")]

    mapping = {int(source, 16): "".join(chr(int(ch, 16)) for ch in target.split())
               for source, target, _ in records(CONFUSABLES_PATH)}
    ranges = []
    for interval, script in records(SCRIPTS_PATH):
        first, _, last = interval.partition("..")
        ranges.append((int(first, 16), int(last or first, 16), script))
    ranges.sort()
    return UnicodeData(mapping, tuple(ranges), tuple(row[0] for row in ranges))


@dataclass(frozen=True, slots=True)
class CatalogV3:
    brands: dict[str, DirectoryBrand]
    owners: dict[str, tuple[str, ...]]
    aliases: dict[str, tuple[Alias, ...]]
    aliases_by_brand: dict[str, tuple[Alias, ...]]
    deletions: dict[str, tuple[str, ...]]
    skeletons: dict[str, tuple[str, ...]]
    unicode: UnicodeData
    relationships: dict[tuple[str, str], str]
    search_rows: tuple[tuple[str, str], ...]
    stats: dict
    sha256: str
    reviewed_at: str

    def candidates(self, value: str, *, limit: int = MAX_CANDIDATES) -> list[str]:
        if not _LOOKALIKE_MIN - 1 <= len(value) <= _LOOKALIKE_MAX + 1:
            return []
        candidates = set()
        for key in deletion_keys(value, edit_budget(len(value) + 1)):
            candidates.update(self.deletions.get(key, ()))
        return sorted(candidates, key=lambda k: (abs(len(k) - len(value)), k))[:limit]

    def directory(self, query: str, category: str, scope: str, page: int) -> dict:
        terms = words(query)
        matched = [self.brands[brand_id] for brand_id, searchable in self.search_rows
                   if (not category or self.brands[brand_id].category == category)
                   and (not scope or self.brands[brand_id].scope == scope)
                   and all(word in searchable for word in terms)]
        start = (page - 1) * 18
        return {
            "catalog_version": CATALOG_VERSION, "catalog_sha256": self.sha256,
            "reviewed_at": self.reviewed_at, "stats": self.stats,
            "page": page, "page_size": 18, "total": len(matched),
            "entries": [self.brand_details(brand) for brand in matched[start:start + 18]],
        }

    def brand_details(self, brand: DirectoryBrand) -> dict:
        aliases = self.aliases_by_brand.get(brand.brand_id, ())
        return {
            "brand_id": brand.brand_id, "name": brand.name, "domains": brand.domains,
            "category": brand.category, "vietnam_scope": brand.scope,
            "aliases": [{"label": alias.label, "specific": alias.specific} for alias in aliases],
            "approximate": any(alias.specific and _LOOKALIKE_MIN <= len("".join(words(alias.label))) <= _LOOKALIKE_MAX
                               for alias in aliases),
            "sources": [{"domain": d, "source_url": s, "verified_at": v} for d, s, v in brand.provenance],
        }


def _metadata():
    reference = load_reference()
    index = load_catalog()
    if not reference.is_fully_verified:
        raise ValueError("Reference provenance is incomplete")
    with REFERENCE_PATH.open(encoding="utf-8", newline="") as stream:
        base = {row["brand_id"]: row for row in csv.DictReader(stream)}
    with CATALOG_PATH.open(encoding="utf-8", newline="") as stream:
        rows = defaultdict(list)
        for row in csv.DictReader(stream):
            rows[row["brand_id"]].append(row)
    brands = {}
    aliases = []
    for brand in reference.brands:
        row = base[brand.brand_id]
        domains = tuple(sorted(brand.official_domains))
        scope = VIETNAM_SCOPES[1] if brand.brand_id in {"shopee", "lazada", "jtexpress"} else VIETNAM_SCOPES[0]
        brands[brand.brand_id] = DirectoryBrand(
            brand.brand_id, brand.canonical_name, domains, row["sector"], scope,
            tuple((domain, row["source_url"], row["source_accessed"]) for domain in domains),
        )
        aliases.extend((key, Alias(brand.brand_id, label, len(key) >= 4 and key not in _COMMON))
                       for label in [brand.canonical_name, *row["aliases"].split("|")]
                       if (key := "".join(words(label))))
    for brand_id, brand in index.by_id.items():
        entries = rows[brand_id]
        first = entries[0]
        brands[brand_id] = DirectoryBrand(
            brand_id, brand.name, brand.domains, first["category"], first["vietnam_scope"],
            tuple((row["official_domain"], row["source_url"], row["verified_at"]) for row in entries),
        )
        aliases.extend((key, Alias(brand_id, label, len(key) >= 4 and key not in _COMMON))
                       for label in first["aliases"].split("|") if (key := "".join(words(label))))
    return brands, aliases


def load_catalog_v3(directory: Path = RESOURCE_DIR) -> CatalogV3:
    raw_manifest = (directory / MANIFEST_PATH).read_bytes()
    manifest = json.loads(raw_manifest)
    if (manifest["version"] != CATALOG_VERSION or manifest["engine_version"] != ENGINE_VERSION
            or manifest["unicode_data"] != "16.0.0" or set(manifest["assets"]) != _ASSETS):
        raise ValueError("Unexpected inspection v3 manifest")
    for name, expected in manifest["assets"].items():
        if hashlib.sha256((directory / name).read_bytes()).hexdigest() != expected:
            raise ValueError("Inspection v3 resource integrity")
    if any(hashlib.sha256(source.read_bytes()).hexdigest() != manifest["assets"][source.name]
           for source in (REFERENCE_PATH, CATALOG_PATH)):
        raise ValueError("Unexpected upstream catalog revision")
    brands, base = _metadata()
    aliases = defaultdict(dict)
    for key, alias in base:
        aliases[key].setdefault(alias.brand_id, alias)
    with (directory / ALIAS_PATH).open(encoding="utf-8", newline="") as stream:
        reader = csv.DictReader(stream)
        if reader.fieldnames != ["brand_id", "alias", "specificity", "source_url"]:
            raise ValueError("Unexpected alias columns")
        rows = list(reader)
    if len(rows) != manifest["alias_overlay_rows"]:
        raise ValueError("Unexpected alias count")
    overlay_seen = set()
    for row in rows:
        brand_id, label, specificity, source = (row[name] for name in reader.fieldnames)
        key = "".join(words(label))
        if (brand_id not in brands or not 2 <= len(key) <= 64 or len(words(label)) > 5
                or key in STOPLIST or specificity not in {"specific", "context"}
                or (specificity == "specific" and (len(key) < 4 or key in _COMMON))
                or (key, brand_id) in overlay_seen):
            raise ValueError("Invalid or duplicate alias admission")
        _source_hostname(source)
        overlay_seen.add((key, brand_id))
        previous = aliases[key].get(brand_id)
        if previous is None or previous.specific != (specificity == "specific"):
            aliases[key][brand_id] = Alias(brand_id, label, specificity == "specific")
    if any(len(items) > 1 and any(a.specific for a in items.values()) for items in aliases.values()):
        raise ValueError("Ambiguous alias admitted as specific")
    unicode = _unicode_tables(directory)
    owners, by_brand, deletions, skeletons = (defaultdict(list) for _ in range(4))
    for brand in brands.values():
        for domain in brand.domains:
            owners[domain].append(brand.brand_id)
    approx_brands = set()
    fuzzy_keys = 0
    for key, members in sorted(aliases.items()):
        for alias in members.values():
            by_brand[alias.brand_id].append(alias)
        if _LOOKALIKE_MIN <= len(key) <= _LOOKALIKE_MAX and len(members) == 1:
            [alias] = members.values()
            if alias.specific:
                approx_brands.add(alias.brand_id)
                fuzzy_keys += 1
                for deletion in deletion_keys(key, edit_budget(len(key))):
                    deletions[deletion].append(key)
                skeletons[unicode.skeleton(key)].append(key)
    relations = {}
    for row in manifest["relationships"]:
        domain, owner, related, host, source = (
            row[key] for key in ("domain", "owner", "related", "host", "source_url")
        )
        if (owner == related or related not in brands or owner not in owners.get(domain, ())
                or not (host == domain or host.endswith("." + domain))
                or _source_hostname(source) != host):
            raise ValueError("Relationship scope not verified in the catalog")
        relations[(host, related)] = source
    search_rows = tuple(
        (brand.brand_id, " ".join(words(" ".join([brand.name, *brand.domains,
                   *(alias.label for alias in by_brand[brand.brand_id])]))))
        for brand in sorted(brands.values(), key=lambda x: (words(x.name), x.brand_id))
    )
    stats = {
        "brands": len(brands), "domains": len(owners), "aliases": len(aliases),
        "brands_with_aliases": sum(bool(items) for items in by_brand.values()),
        "approximate_aliases": fuzzy_keys, "approximate_brands": len(approx_brands),
        "categories": sorted({brand.category for brand in brands.values()}),
        "vietnam_scopes": sorted({brand.scope for brand in brands.values()}),
    }
    if manifest["counts"] != stats:
        raise ValueError("Inspection catalog manifest counts differ")
    date.fromisoformat(manifest["reviewed_at"])
    return CatalogV3(brands, {key: tuple(values) for key, values in owners.items()},
                     {key: tuple(values.values()) for key, values in aliases.items()},
                     {key: tuple(values) for key, values in by_brand.items()},
                     {key: tuple(values) for key, values in deletions.items()},
                     {key: tuple(values) for key, values in skeletons.items()},
                     unicode, relations, search_rows, stats,
                     hashlib.sha256(raw_manifest).hexdigest(), manifest["reviewed_at"])


_cache_lock = Lock()


@lru_cache(maxsize=1)
def _cached_catalog() -> CatalogV3 | None:
    try:
        return load_catalog_v3()
    except (OSError, ValueError, TypeError, KeyError, csv.Error, UnicodeError):
        return None


def active_catalog_v3() -> CatalogV3 | None:
    """Serialize the first build; failed assets remain unavailable until restart."""
    with _cache_lock:
        return _cached_catalog()
