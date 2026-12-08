"""Offline comparison on a fixed synthetic holdout, separate from Teacher."""
from __future__ import annotations

import argparse
from collections import Counter
import csv
import hashlib
import json
from pathlib import Path
import platform
import resource
from statistics import median, quantiles
from time import perf_counter_ns

from phishguard_vn.inspection_catalog import load_catalog
from phishguard_vn.inspection_catalog_v3 import load_catalog_v3
from phishguard_vn.url_inspection import inspect_url
from phishguard_vn.url_inspection_v3 import inspect_url_v3

ROOT = Path(__file__).resolve().parents[1]
HISTORICAL = ROOT / "tests/fixtures/brand_catalog_eval.csv"
HOLDOUT = ROOT / "tests/fixtures/brand_inspection_v3_holdout.json"
HOST_RULES = {"brand_in_domain", "brand_in_subdomain"}
APPROX_RULES = {"brand_typo_score", "homoglyph_brand_hit"}


def legacy(url, catalog):
    result = inspect_url(url, catalog=catalog)
    official = set(result["official_brand_ids"])
    signals = {(brand, "reference_domain_match") for brand in official}
    for row in result["matches"]:
        brand, rule = row["brand_id"], row["rule"]
        if not brand:
            continue
        if rule in HOST_RULES and brand not in official:
            signals.add((brand, "hostname_brand_mismatch"))
        elif rule == "brand_in_path":
            signals.add((brand, "contextual_mention"))
        elif rule in APPROX_RULES and brand not in official:
            signals.add((brand, "possible_lookalike"))
    return signals


def current(url, catalog):
    return {(brand["brand_id"], item["type"])
            for brand in inspect_url_v3(url, catalog)["findings"] for item in brand["evidence"]}


def measure(call, url):
    start = perf_counter_ns()
    try:
        if url.lower().startswith("ftp://"):
            raise ValueError("Unsupported HTTP scheme")
        signals = call(url)
        valid = True
    except ValueError:
        signals, valid = set(), False
    return valid, signals, (perf_counter_ns() - start) / 1e6


def summary(rows, outcomes):
    ids = Counter()
    types = Counter()
    per_group = {}
    regressions = []
    for row, (valid, actual, _) in zip(rows, outcomes, strict=True):
        expected = {tuple(pair) for pair in row["expected"]}
        expected_ids = {brand for brand, _ in expected}
        actual_ids = {brand for brand, _ in actual}
        stats = per_group.setdefault(row["group"], Counter())
        stats["cases"] += 1
        stats["identity_correct"] += valid == row["valid"] and actual_ids == expected_ids
        stats["all_evidence_correct"] += valid == row["valid"] and actual == expected
        stats["wrong_association"] += bool(actual_ids - expected_ids)
        ids["tp"] += len(actual_ids & expected_ids)
        ids["fp"] += len(actual_ids - expected_ids)
        ids["fn"] += len(expected_ids - actual_ids)
        for _, evidence in expected & actual:
            types[evidence] += 1
        if valid != row["valid"] or actual != expected:
            regressions.append({"case_id": row["id"], "group": row["group"],
                                "missing": sorted(expected - actual), "extra": sorted(actual - expected),
                                "validation_ok": valid == row["valid"]})
    tp, fp, fn = (ids[name] for name in ("tp", "fp", "fn"))
    groups = {name: dict(values) for name, values in per_group.items()}
    return {
        "cases": len(rows), "identity_pairs": dict(ids), "precision": tp / (tp + fp),
        "recall": tp / (tp + fn), "f1": 2 * tp / (2 * tp + fp + fn),
        "all_evidence_correct": sum(group["all_evidence_correct"] for group in groups.values()),
        "correct_evidence_by_type": dict(types), "groups": groups, "differences": regressions,
    }


def timed(values):
    cuts = quantiles(values, n=100, method="inclusive")
    return {"samples": len(values), "p50": median(values), "p95": cuts[94], "p99": cuts[98]}


def run(rounds):
    start = perf_counter_ns()
    old = load_catalog()
    v2_load = (perf_counter_ns() - start) / 1e6
    start = perf_counter_ns()
    new = load_catalog_v3()
    v3_load = (perf_counter_ns() - start) / 1e6
    rows = json.loads(HOLDOUT.read_text(encoding="utf-8"))["cases"]
    arms = {"reference_v1": lambda url: legacy(url, None),
            "inspection_v2": lambda url: legacy(url, old),
            "inspection_v3": lambda url: current(url, new)}
    result = {}
    for name, call in arms.items():
        first = [measure(call, row["url"]) for row in rows]
        samples = [measure(call, row["url"])[2] for _ in range(rounds) for row in rows if row["valid"]]
        result[name] = summary(rows, first) | {"latency_ms": timed(samples)}
    history = {}
    with HISTORICAL.open(encoding="utf-8") as stream:
        for row in csv.DictReader(stream):
            if row["case_id"] in {"E77", "E81", "E82", "E83", "E84", "E85"}:
                history[row["case_id"]] = sorted(current(row["url"], new))
    return {
        "platform": platform.platform(),
        "protocol": "synthetic held-out URL evidence, not Teacher evaluation or independently labeled field data",
        "holdout_sha256": hashlib.sha256(HOLDOUT.read_bytes()).hexdigest(),
        "catalog_sha256": new.sha256, "catalog": new.stats, "v2_index_ms": v2_load,
        "v3_incremental_index_ms": v3_load, "candidate_lookup_ms": timed([
            (lambda start, token: (new.candidates(token), (perf_counter_ns() - start) / 1e6)[1])
            (perf_counter_ns(), key) for key in new.aliases
        ]),
        "ru_maxrss_bytes": resource.getrusage(resource.RUSAGE_SELF).ru_maxrss *
                        (1 if platform.system() == "Darwin" else 1024),
        "historical_review": history, "results": result,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rounds", type=int, default=8)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.rounds < 1:
        parser.error("--rounds must be positive")
    output = json.dumps(run(args.rounds), ensure_ascii=False, indent=2) + "\n"
    if args.output:
        args.output.write_text(output, encoding="utf-8")
    else:
        print(output, end="")
