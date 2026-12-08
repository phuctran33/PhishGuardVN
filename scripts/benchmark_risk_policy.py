"""Passive detection benchmark on pinned URL metadata and frozen release artifacts."""
import argparse
from collections import Counter
import csv
import gzip
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
from time import perf_counter
from zipfile import ZipFile

import numpy as np
import pandas as pd
from sklearn.metrics import average_precision_score, roc_auc_score, roc_curve
from threadpoolctl import threadpool_limits

from evaluate_official_test import verified_freeze
from ml_evidence_data import ROOT, TABLES, frozen_train, read_json, sha256, write_json
from prepare_android_mlp import ARTIFACT, MANIFEST_FILE, load_student, verified_research
from phishguard_vn.inspection_catalog_v3 import load_catalog_v3
from phishguard_vn.released_teacher import load_released_teacher
from phishguard_vn.risk_policy import InspectionSignal, ModelSignal, assess_risk
from phishguard_vn.stacking import canonical_url, choose_threshold
from phishguard_vn.url_input import parse_product_url
from phishguard_vn.url_inspection_v3 import inspect_url_v3

BASELINE = "cce694634ba78829a12c4d43957fdf3ac6278505"
ARCHIVE = ROOT / "data/dataset_url.csv"
TEACHER_OOF = TABLES / "stacking/candidate/train_threshold_oof.csv.gz"
TARGETS = (0.01, 0.02, 0.03, 0.05)
SHARDS = {
    "development": ("train-000", "train-010", "train-027", "train-043"),
    "holdout": ("test-000", "test-004", "test-009", "test-013"),
}
WINDOWS = {
    "development": ("2024-07-01", "2025-05-31"),
    "calibration": ("2025-06-01", "2025-09-08"),
    "holdout": ("2025-10-01", "2025-12-31"),
}
SEED = 27
UCI_SHA256 = "0a639fd03aea6308c5b1c10c92aa23c2ce1505447a9137271865cd0badc9a59a"
PER_SITE_CLASS = 3
PER_CLASS = 2500
LOCK_FILES = (
    "scripts/benchmark_risk_policy.py", "scripts/fetch_phreshphish_urls.py",
    "src/phishguard_vn/risk_policy.py", "src/phishguard_vn/url_inspection_v3.py",
    "src/phishguard_vn/inspection_catalog_v3.py", "src/phishguard_vn/url_input.py",
    "src/phishguard_vn/resources/brand_catalog_v3.manifest.json",
    "mobile/app/assets/brand_catalog_offline.json", "mobile/app/tool/benchmark_risk.dart",
    "mobile/packages/phishguard_features/lib/offline_brand.dart",
    "mobile/packages/phishguard_features/lib/risk_policy.dart",
)
WARNING_TYPES = {"hostname_brand_mismatch", "possible_lookalike"}
THRESHOLDS = {
    "teacher": read_json(ROOT / "configs/teacher_lock.json")["threshold"],
    "student": read_json(ARTIFACT / MANIFEST_FILE)["threshold"],
}
VERSIONS = {"teacher": "teacher-stacking-v2", "student": "student-mlp-kd-int8-v1"}


def binary(y, raised):
    tp = int(np.count_nonzero(raised & y))
    fp = int(np.count_nonzero(raised & ~y))
    fn, tn = int(y.sum()) - tp, int((~y).sum()) - fp
    recall = tp / (tp + fn) if tp + fn else None
    fpr = fp / (fp + tn) if fp + tn else None
    return dict(tp=tp, tn=tn, fp=fp, fn=fn, recall=recall, fpr=fpr,
                fnr=1 - recall if recall is not None else None,
                precision=tp / (tp + fp) if tp + fp else None,
                f1=2 * tp / (2 * tp + fp + fn) if 2 * tp + fp + fn else None,
                balanced_accuracy=(recall + 1 - fpr) / 2 if None not in (recall, fpr) else None)


def score_metrics(y, scores):
    available = np.isfinite(scores)
    if not available.any() or len(np.unique(y[available])) < 2:
        return None
    labels, valid = y[available], scores[available]
    fpr, recall, _ = roc_curve(labels, valid, drop_intermediate=False)
    return dict(roc_auc=roc_auc_score(labels, valid), ap=average_precision_score(labels, valid),
                fixed_fpr_recall={str(f): float(recall[fpr <= f].max()) for f in TARGETS},
                scored=int(available.sum()))


def oof_operating_points(research):
    folder, _ = verified_research(research)
    revision = subprocess.check_output(["git", "-C", str(research), "rev-parse", "HEAD"], text=True).strip()
    manifest = read_json(ARTIFACT / MANIFEST_FILE)
    if revision != manifest["research_revision"]:
        raise ValueError("Unexpected Student research revision")
    student_source = "src/phishguard_vn/student.py"
    archived = subprocess.check_output(["git", "-C", str(research), "show", f"{revision}:{student_source}"])
    if archived != (research / student_source).read_bytes():
        raise ValueError("Student threshold selector changed")
    spec = importlib.util.spec_from_file_location("archived_student", research / student_source)
    archived_student = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(archived_student)
    train = frozen_train().set_index("id")
    t = pd.read_csv(TEACHER_OOF).set_index("id")
    archive = folder / "mlp_compression_oof.csv.gz"
    if sha256(archive) != manifest["operating_point"]["oof_file_sha256"]:
        raise ValueError("Student OOF archive changed")
    archive_rows = pd.read_csv(archive)
    s = archive_rows.loc[archive_rows.seed.eq(manifest["training"]["seed"])]
    f32 = s.loc[s.encoding.eq("float32")].set_index("id")
    int8 = s.loc[s.encoding.eq("int8")].set_index("id")
    aligned = []
    for source in (t, int8, f32):
        if not source.index.is_unique or set(train.index) != set(source.index):
            raise ValueError("Out-of-fold rows do not cover the frozen Train Core IDs")
        rows = source.loc[train.index]
        np.testing.assert_array_equal(rows.y_true, train.target)
        if "fold_id" in rows:
            np.testing.assert_array_equal(rows.fold_id, train.fold_id)
        aligned.append(rows.score.to_numpy())
    teacher, student, float32 = aligned
    y = train.target.to_numpy(dtype=bool)
    results = {}
    for name, scores in (("teacher", teacher), ("student", student)):
        official = THRESHOLDS[name]
        selector = choose_threshold if name == "teacher" else archived_student.choose_threshold
        points = {str(target): selector(y, scores, target) for target in TARGETS}
        if abs(points["0.01"] - official) > 1e-14:
            raise ValueError("Original operating point does not reproduce")
        results[name] = {
            "score_metrics": score_metrics(y, scores),
            "official": dict(threshold=official, **binary(y, scores >= official)),
            "points": {key: dict(threshold=value, **binary(y, scores >= value))
                       for key, value in points.items()},
        }
    error = abs(student - float32)
    threshold = THRESHOLDS["student"]
    return dict(rows=len(y), teacher_oof_sha256=sha256(TEACHER_OOF),
                student_oof_sha256=sha256(archive), student_seed=manifest["training"]["seed"],
                models=results, quantization=dict(
                    mean_abs=float(error.mean()), p95_abs=float(np.quantile(error, .95)),
                    max_abs=float(error.max()),
                    disagreements=int(np.count_nonzero((student >= threshold) != (float32 >= threshold))),
                    float32=binary(y, float32 >= threshold), int8=binary(y, student >= threshold)))


def facts(url):
    parsed = parse_product_url(url)
    if not parsed.is_valid:
        return None, None, None
    return canonical_url(url), parsed.registrable_domain, parsed


def history():
    raw, canonical, sites = set(), set(), set()
    with ARCHIVE.open(encoding="utf-8", newline="") as stream:
        for row in csv.DictReader(stream):
            if row["channel"] != "url" or not row["url"]:
                continue
            raw.add(row["url"])
            token, site, _ = facts(row["url"])
            if token:
                canonical.add(token)
            # The historical domain column also covers legacy parser inputs.
            sites.update(d for d in (site, row["domain"]) if d)
    return raw, canonical, sites


def sample(path, part, excluded):
    if part == "cross_source":
        if sha256(path) != UCI_SHA256:
            raise ValueError("Unexpected PhiUSIIL dataset hash")
        return sample_rows(uci_rows(path), part, excluded)
    with path.open(encoding="utf-8", newline="") as stream:
        return sample_rows(csv.DictReader(stream), part, excluded)


def uci_rows(path):
    with ZipFile(path) as archive, archive.open("PhiUSIIL_Phishing_URL_Dataset.csv") as member:
        for index, row in enumerate(csv.DictReader(io.TextIOWrapper(member, encoding="utf-8-sig"))):
            yield {
                "shard": "uci-967", "sha256": f"uci-967:{index}",
                "date": "", "target": "", "lang": "", "url": row["URL"],
                "label": {"0": "phish", "1": "benign"}.get(row["label"], ""),
            }


def sample_rows(rows, part, excluded):
    early, late = WINDOWS.get(part, ("", ""))
    shards = (("uci-967",) if part == "cross_source"
              else SHARDS["holdout" if part == "holdout" else "development"])
    raw_seen, keys_seen, sites_seen = excluded
    audit = Counter()
    eligible = []
    for row in rows:
        audit["source_rows"] += 1
        if row["shard"] not in shards:
            raise ValueError("Unexpected source shard")
        if not early <= row["date"] <= late:
            audit["outside_time_window"] += 1
            continue
        if row["label"] not in {"benign", "phish"}:
            audit["unknown_label"] += 1
            continue
        url = row["url"]
        token, site, parsed = facts(url)
        collisions = (url in raw_seen, token in keys_seen, site in sites_seen)
        if any(collisions):
            audit["overlap_excluded"] += 1
            for key, collision in zip(("raw", "canonical", "site"), collisions, strict=True):
                audit[f"overlap_{key}"] += collision
            continue
        key = token or url
        identifier = hashlib.sha256(f"{SEED}:{row['sha256']}:{key}".encode()).hexdigest()
        eligible.append(dict(
            id=identifier, url=url, key=key, target=row["label"] == "phish",
            group=site or ("ip:" + parsed.hostname if parsed is not None else identifier),
            site=site, date=row["date"], valid=parsed is not None,
            full_url=bool(parsed and (parsed.path.strip("/") or parsed.query)),
            query=bool(parsed and parsed.query),
            vietnamese=row["lang"] == "vi" or bool(site and site.endswith(".vn")),
            target_reported=bool(row["target"].strip()),
        ))
    conflicts = {}
    for row in eligible:
        conflicts.setdefault(row["key"], set()).add(row["target"])
    selected, keys = [], set()
    counts, groups = Counter(), Counter()
    for row in sorted(eligible, key=lambda item: item["id"]):
        if len(conflicts[row["key"]]) > 1:
            audit["conflicting_label_rows"] += 1
            continue
        if row["key"] in keys:
            audit["duplicate_canonical"] += 1
            continue
        keys.add(row["key"])
        group = (row["group"], row["target"])
        if groups[group] == PER_SITE_CLASS or counts[row["target"]] == PER_CLASS:
            audit["sampling_cap"] += 1
            continue
        groups[group] += 1
        counts[row["target"]] += 1
        selected.append(row)
    if len(counts) != 2:
        raise ValueError(f"{part} requires independently labeled positives and negatives")
    # Reserve every eligible URL/site, including unsampled rows, before the next window.
    raw_seen.update(row["url"] for row in eligible)
    keys_seen.update(row["key"] for row in eligible)
    sites_seen.update(row["site"] for row in eligible if row["site"])
    ledger = sorted(row["id"] for row in selected)
    return selected, dict(audit, rows=len(selected), positives=counts[True], negatives=counts[False],
                          groups=len({row["group"] for row in selected}),
                          date_min=min(row["date"] for row in selected),
                          date_max=max(row["date"] for row in selected),
                          sample_sha256=hashlib.sha256("\n".join(ledger).encode()).hexdigest())


def predecessor(baseline, rows):
    revision = subprocess.check_output(["git", "-C", str(baseline), "rev-parse", "HEAD"], text=True).strip()
    if revision != BASELINE:
        raise ValueError("Incorrect baseline checkout")
    code = """
import json, sys
from phishguard_vn.inspection_catalog_v3 import load_catalog_v3
from phishguard_vn.url_inspection_v3 import inspect_url_v3
catalog = load_catalog_v3()
for url in json.load(sys.stdin):
    if url is None:
        print("false")
        continue
    result = inspect_url_v3(url, catalog)
    print(json.dumps(any(hit["type"] in ("hostname_brand_mismatch", "possible_lookalike")
                         for group in result["findings"] for hit in group["evidence"])))
"""
    args = dict(input=json.dumps([r["url"] if r["valid"] else None for r in rows]),
                text=True, cwd=baseline, env=dict(os.environ, PYTHONPATH=str(baseline / "src")))
    result = subprocess.check_output([sys.executable, "-c", code], **args)
    return np.array([json.loads(line) for line in result.splitlines()], dtype=bool)


def score_engines(args, rows):
    catalog = load_catalog_v3()
    teacher = load_released_teacher(ROOT)
    student = load_student()
    scores = {engine: np.full(len(rows), np.nan) for engine in VERSIONS}
    inspection, times, broad_new, errors = [], [], [], Counter()
    teacher_times, student_times = [], []
    valid = [index for index, row in enumerate(rows) if row["valid"]]
    with threadpool_limits(limits=1):
        for offset in range(0, len(valid), 256):
            indices = valid[offset:offset + 256]
            values = [rows[index]["url"] for index in indices]
            try:
                output = teacher.predict_batch(values)
                scores["teacher"][indices] = [entry["score"] for entry in output]
            except ValueError:
                for index in indices:
                    try:
                        scores["teacher"][index] = teacher.predict_one(rows[index]["url"])["score"]
                    except ValueError:
                        errors["teacher"] += 1
        for index, row in enumerate(rows):
            result = None
            if row["valid"]:
                if len(teacher_times) < 128 and np.isfinite(scores["teacher"][index]):
                    started = perf_counter()
                    teacher.predict_one(row["url"])
                    teacher_times.append((perf_counter() - started) * 1000)
                started = perf_counter()
                try:
                    scores["student"][index] = student.predict(row["url"])["score"]
                except ValueError:
                    errors["student"] += 1
                student_times.append((perf_counter() - started) * 1000)
                start = perf_counter()
                try:
                    result = inspect_url_v3(row["url"], catalog)
                except Exception:
                    errors["web_inspection"] += 1
                times.append((perf_counter() - start) * 1000)
            inspection.append(InspectionSignal.from_web(result) if result is not None else None)
            broad_new.append(result is not None and any(
                item["type"] in WARNING_TYPES for brand in result["findings"] for item in brand["evidence"]))
    request = "".join(json.dumps({"id": row["id"], "url": row["url"]}) + "\n" for row in rows)
    dart = subprocess.check_output([args.dart, "--packages=.dart_tool/package_config.json",
                                    "tool/benchmark_risk.dart", "assets"],
                                   input=request, text=True, cwd=ROOT / "mobile/app")
    mobile = [json.loads(line) for line in dart.splitlines()]
    if [r["id"] for r in mobile] != [r["id"] for r in rows]:
        raise ValueError("Dart runner did not preserve the benchmark sample")
    latency = {key: quantiles(values) for key, values in (
        ("web_inspection", times), ("python_teacher", teacher_times), ("python_student", student_times)
    )}
    return scores, inspection, mobile, np.array(broad_new, dtype=bool), errors, latency


def quantiles(values):
    if not values:
        return None
    return dict(zip(("p50", "p95"), np.quantile(values, (.5, .95)).tolist(), strict=True)) | {"rows": len(values)}


def interval(weights, numerator, denominator):
    total, yes = weights @ denominator, weights @ numerator
    if not np.any(total):
        return None
    return np.quantile(yes[total > 0] / total[total > 0], (.025, .975)).tolist()


def compare(y, original, warning, domain, weights):
    value = binary(y, warning)
    delta = warning.astype(int) - original.astype(int)
    weights_for = lambda values: np.bincount(domain, weights=values, minlength=weights.shape[1])
    for label, mask in (("recall", y), ("fpr", ~y)):
        total = weights_for(mask)
        value[f"{label}_ci95"] = interval(weights, weights_for(warning & mask), total)
        value[f"delta_{label}_ci95"] = interval(weights, weights_for(delta * mask), total)
    return value | dict(extra_tp=int(np.sum(delta[y] == 1)), lost_tp=int(np.sum(delta[y] == -1)),
                        extra_fp=int(np.sum(delta[~y] == 1)), removed_fp=int(np.sum(delta[~y] == -1)))


def report(args, rows, oof, selected):
    score, scopes, android, new_warnings, failures, timing = score_engines(args, rows)
    y = np.array([row["target"] for row in rows], dtype=bool)
    valid = np.array([row["valid"] for row in rows], dtype=bool)
    _, domain = np.unique([row["group"] for row in rows], return_inverse=True)
    n = int(domain.max()) + 1
    weights = np.random.default_rng(SEED).multinomial(n, np.full(n, 1 / n), size=600).astype(float)
    old_warnings = predecessor(args.baseline, rows)
    arms, points, parity = {}, {}, {}
    for name, values in score.items():
        cutoff = THRESHOLDS[name]
        original = values >= cutoff
        mobile_scores = np.array([row.get(name, np.nan) for row in android])
        finite = np.isfinite(values) & np.isfinite(mobile_scores)
        delta = abs(values[finite] - mobile_scores[finite])
        parity[name] = dict(comparable=int(finite.sum()), python_only=int(np.sum(np.isfinite(values) & ~finite)),
                            dart_only=int(np.sum(np.isfinite(mobile_scores) & ~finite)),
                            max_abs=float(delta.max()) if delta.size else None,
                            p95_abs=float(np.quantile(delta, .95)) if delta.size else None,
                            over_1e_9=int(np.sum(delta > 1e-9)),
                            label_disagreements=int(np.sum(original[finite] != (mobile_scores[finite] >= cutoff))))
        points[name] = {key: dict(threshold=point["threshold"],
                                  **binary(y, values >= point["threshold"]))
                        for key, point in oof["models"][name]["points"].items()}
        has_score = np.isfinite(values)
        model_levels = np.where(original, "high_risk", np.where(has_score, "no_clear_signal", "inconclusive"))
        use = selected.get(name)
        threshold = points[name][use]["threshold"] if use else None
        candidate_levels = model_levels.copy()
        if threshold is not None:
            candidate_levels[~original & (values >= threshold)] = "caution"
        arms[f"{name}_official"] = (name, model_levels)
        arms[f"{name}_score_preview"] = (name, candidate_levels)
        for variant in ("policy", "brand_policy"):
            offline = np.array([row.get(f"{name}_{variant}", "inconclusive") for row in android])
            arms[f"android_{name}_{variant}"] = (name, offline)
        mobile_preview = arms[f"android_{name}_brand_policy"][1].copy()
        if threshold is not None:
            mobile_preview[(mobile_preview != "high_risk") & (mobile_scores >= threshold)] = "caution"
        arms[f"android_{name}_combined_preview"] = (name, mobile_preview)

    official = score["teacher"] >= THRESHOLDS["teacher"]
    teacher_levels = arms["teacher_official"][1]
    for mode, signals in (("previous_brand", old_warnings), ("improved_brand", new_warnings)):
        arms[f"teacher_{mode}"] = ("teacher", np.where(signals & ~official, "caution", teacher_levels))

    teacher_models = [ModelSignal(VERSIONS["teacher"], value >= THRESHOLDS["teacher"], value,
                                 THRESHOLDS["teacher"]) if np.isfinite(value) else None
                      for value in score["teacher"]]
    chosen = selected.get("teacher")
    candidate = points["teacher"][chosen]["threshold"] if chosen else None
    for suffix, brand, boundary in (("policy", False, None), ("brand_policy", True, None),
                                    ("combined_preview", True, candidate)):
        levels = [assess_risk(model, scope, invalid_input=not valid[index],
                              experimental_brand=brand, research_threshold=boundary)["risk_level"]
                  for index, (model, scope) in enumerate(zip(teacher_models, scopes, strict=True))]
        arms[f"web_{suffix}"] = ("teacher", np.asarray(levels))

    output = {}
    for name, (engine, levels) in arms.items():
        original = score[engine] >= THRESHOLDS[engine]
        red = levels == "high_risk"
        all_warnings = red | (levels == "caution")
        output[name] = dict(
            red=compare(y, original, red, domain, weights),
            red_amber=compare(y, original, all_warnings, domain, weights),
            level_counts=dict(Counter(levels.tolist())),
            coverage=float(np.mean(levels != "inconclusive")),
            abstention_rate=float(np.mean(levels == "inconclusive")),
            slices={key: binary(y[mask], all_warnings[mask]) | {"rows": int(mask.sum())}
                    for key, mask in ((key, np.array([row[key] for row in rows], dtype=bool))
                                      for key in ("full_url", "query", "vietnamese", "target_reported"))},
        )
    t, s = (score[name] >= THRESHOLDS[name] for name in ("teacher", "student"))
    comparable = np.isfinite(score["teacher"]) & np.isfinite(score["student"])
    return dict(
        official_score={key: score_metrics(y, data) for key, data in score.items()},
        invalid_input_rate=float(np.mean(~valid)),
        android_invalid_input_rate=float(np.mean([not row["valid"] for row in android])),
        web_inspection_failure_rate=failures["web_inspection"] / len(rows),
        web_partial_inspections=sum(item is not None and not item.complete for item in scopes),
        android_partial_inspections=sum(row.get("scope_limits") not in (None, []) for row in android),
        android_failures={key: sum(row.get(f"{key}_failed", False) for row in android)
                          for key in ("inspection", "teacher", "student")},
        inference_failures=dict(failures),
        threshold_points=points, arms=output, parity=parity,
        disagreement=dict(paired_scored=int(comparable.sum()),
                          teacher_only_phish=int(np.sum(y & t & ~s & comparable)),
                          student_only_phish=int(np.sum(y & s & ~t & comparable)),
                          teacher_only_benign=int(np.sum(~y & t & ~s & comparable)),
                          student_only_benign=int(np.sum(~y & s & ~t & comparable))),
        latency_ms=dict(**timing,
                        **{f"dart_{key}": quantiles([row[f"{key}_us"] / 1000 for row in android
                                                     if f"{key}_us" in row])
                           for key in ("inspection", "teacher", "student")}),
    )


def select_points(calibration):
    selected, previews = {}, {}
    for engine, points in calibration["threshold_points"].items():
        official = calibration["arms"][f"{engine}_official"]["red"]
        admissible = [(key, point) for key, point in points.items()
                      if point["threshold"] < THRESHOLDS[engine]
                      and point["fpr"] <= .02 and point["recall"] > official["recall"]]
        ranked = sorted(admissible, key=lambda item: (-item[1]["recall"], item[1]["fpr"]))
        selected[engine] = ranked[0][0] if ranked else None
        # Keep the predeclared 2% OOF arm visible when no point qualifies.
        previews[engine] = selected[engine] or "0.02"
    return selected, previews


def historical_check(oof):
    freeze = verified_freeze()
    path = TABLES / "official_test/predictions.csv.gz"
    print("Auditing the published Official Test predictions after threshold selection", file=sys.stderr)
    with gzip.open(path, "rt", encoding="utf-8", newline="") as stream:
        entries = list(csv.DictReader(stream))
    with (ROOT / "data/splits/url_test.csv").open(encoding="utf-8", newline="") as stream:
        raw = {row["id"]: row["url"] for row in csv.DictReader(stream)}
    teacher = load_released_teacher(ROOT)
    student = load_student()
    output = {}
    for engine, tag in (("teacher", "teacher_v2"), ("student", "student_int8")):
        rows = [row for row in entries if row["model"] == tag]
        y = np.array([row["y_true"] == "1" for row in rows], dtype=bool)
        score = np.array([float(row["score"]) for row in rows])
        threshold = THRESHOLDS[engine]
        official = score >= threshold
        np.testing.assert_array_equal(official, [row["prediction"] == "1" for row in rows])
        urls = [raw[row["id"]] for row in rows]
        with threadpool_limits(limits=1):
            if engine == "teacher":
                observed = [row["score"] for row in teacher.predict_batch(urls)]
            else:
                observed = [student.predict(url)["score"] for url in urls]
        np.testing.assert_allclose(observed, score, atol=1e-12, rtol=0)
        np.testing.assert_array_equal(np.asarray(observed) >= threshold, official)
        output[engine] = dict(official=binary(y, official), scores=score_metrics(y, score),
                              replay_max_abs=float(np.max(np.abs(observed - score))),
                              points={key: binary(y, score >= data["threshold"])
                                      for key, data in oof["models"][engine]["points"].items()})
    return dict(sha256=sha256(path), frozen_at=freeze["frozen_at"], models=output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("development", "holdout"))
    parser.add_argument("--development", required=True, type=Path, help="Projected Train shards")
    parser.add_argument("--holdout", type=Path, help="Projected Test shards. Read only in holdout stage")
    parser.add_argument("--uci", type=Path, help="Optional untouched PhiUSIIL cross-source archive")
    parser.add_argument("--research", required=True, type=Path, help="Pinned Student Research checkout")
    parser.add_argument("--baseline", required=True, type=Path)
    parser.add_argument("--dart", default="dart")
    parser.add_argument("--lock", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    if args.output.exists():
        parser.error("Use a new output file for each benchmark")
    meta = dict(seed=SEED, dates=WINDOWS, shards=SHARDS,
                raw_cap_per_class=PER_CLASS, cap_per_site_class=PER_SITE_CLASS,
                baseline_revision=BASELINE, history_sha256=sha256(ARCHIVE), uci_archive_sha256=UCI_SHA256,
                train_projection_sha256=sha256(args.development),
                files={path: sha256(ROOT / path) for path in LOCK_FILES})
    # Store JSON-native records for a byte-independent lock comparison.
    meta = json.loads(json.dumps(meta))
    oof = oof_operating_points(args.research)
    meta["official_thresholds"] = THRESHOLDS
    meta["teacher_oof_sha256"] = oof["teacher_oof_sha256"]
    meta["student_oof_sha256"] = oof["student_oof_sha256"]
    excluded = history()
    development, dev_audit = sample(args.development, "development", excluded)
    calibration, cal_audit = sample(args.development, "calibration", excluded)
    if args.stage == "development":
        calibration_report = report(args, calibration, oof, {})
        eligible, locked_candidates = select_points(calibration_report)
        preview_thresholds = {
            name: oof["models"][name]["points"][candidate]["threshold"]
            for name, candidate in locked_candidates.items()
        }
        with args.lock.open("x", encoding="utf-8", newline="\n") as stream:
            json.dump(meta | dict(eligible_points=eligible, locked_preview_points=locked_candidates,
                                  preview_thresholds=preview_thresholds,
                                  development=dev_audit, calibration=cal_audit), stream, indent=2)
            stream.write("\n")
        write_json(args.output, dict(oof=oof,
                                     development=report(args, development, oof, locked_candidates),
                                     calibration=calibration_report, development_audit=dev_audit,
                                     calibration_audit=cal_audit, eligible_points=eligible,
                                     locked_preview_points=locked_candidates))
        return
    lock = read_json(args.lock)
    if (any(lock[key] != value for key, value in meta.items())
            or lock["development"] != dev_audit or lock["calibration"] != cal_audit):
        raise ValueError("Code, data or sample changed after policy freeze")
    if args.holdout is None:
        parser.error("--holdout is required in the holdout stage")
    rows, audit = sample(args.holdout, "holdout", excluded)
    result = report(args, rows, oof, lock["locked_preview_points"])
    cross_source = None
    if args.uci is not None:
        rows, secondary_audit = sample(args.uci, "cross_source", excluded)
        cross_source = dict(audit=secondary_audit, result=report(args, rows, oof, lock["locked_preview_points"]))
    write_json(args.output, dict(protocol_sha256=sha256(args.lock), dataset_sha256=sha256(args.holdout),
                                 oof=oof, audit=audit, result=result, historical=historical_check(oof),
                                 cross_source=cross_source, platform=platform.platform()))


if __name__ == "__main__":
    main()
