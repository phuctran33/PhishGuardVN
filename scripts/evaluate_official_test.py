"""Freeze this study's final evaluation, audit the official cohort, then score offline."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
from time import perf_counter

from catboost import CatBoostClassifier
import joblib
import numpy as np
import pandas as pd
from sklearn.metrics import average_precision_score, precision_recall_curve, roc_auc_score, roc_curve
from threadpoolctl import threadpool_limits

from ml_evidence_data import (
    ROOT, SPLITS, TABLES, core_split, environment, frozen_train, id_hash, read_json,
    read_split, sha256, student_bronze_ids, write_json,
)
from phishguard_vn.brand_features import E2_FEATURES, load_reference
from phishguard_vn.data import CORE_TIERS, LABEL_MAP
from phishguard_vn.features import CANDIDATE_FEATURES
from phishguard_vn.modeling import build_dummy_baseline, build_logistic_baseline
from phishguard_vn.released_teacher import load_released_teacher
from phishguard_vn.stacking import canonical_url, raw_frame, validate_urls
from phishguard_vn.teacher import MODEL_VERSION as V1_VERSION, load_teacher
from phishguard_vn.url_parser import SCHEME_RE, parse_url
from prepare_android_mlp import ARTIFACT, MANIFEST_FILE, MODEL_FILE, load_student


OUT = TABLES / "official_test"
CONTROL_DIR = ROOT / "artifacts/official_test_controls"
FREEZE = OUT / "freeze.json"
LIBRARIES = ["scikit-learn", "numpy", "scipy", "pandas", "joblib", "catboost", "tldextract", "idna"]
BRAND_SIGNALS = ["brand_in_domain", "brand_in_subdomain", "brand_in_path",
                 "brand_domain_mismatch", "brand_typo_score", "homoglyph_brand_hit"]
METRICS = ["accuracy", "balanced_accuracy", "precision", "recall", "f1", "specificity",
           "average_precision", "roc_auc", "fpr", "fnr", "tp", "tn", "fp", "fn",
           "prediction_coverage", "class_support"]


def file_record(path):
    return dict(path=str(path.relative_to(ROOT)), sha256=sha256(path), bytes=path.stat().st_size)


def git_revision(ref):
    return subprocess.check_output(["git", "rev-parse", ref], cwd=ROOT, text=True).strip()


def model_record(model, version, path, threshold, rule, selection, preprocessing, features,
                 parameters, score_kind="probability"):
    return dict(model=model, version=version, artifact=file_record(path), threshold=threshold,
                decision_rule=rule, score_kind=score_kind, selected_by=selection,
                preprocessing=preprocessing, feature_schema=features, hyperparameters=parameters)


def freeze_controls(train):
    """Fit only three control pipelines whose recipes are chosen by existing Train CV."""
    baseline = pd.read_csv(TABLES/"04_cv_summary.csv")
    best_lr = baseline[baseline.model.str.startswith("logistic_regression")].sort_values(
        ["f1_phishing_mean", "pr_auc_mean"], ascending=False).iloc[0]
    if best_lr.model != "logistic_regression_balanced":
        raise ValueError("Baseline Train CV selection differs")
    week6 = pd.read_csv(TABLES/"week6/comparison.csv")
    best_e2 = week6[week6.e2_contract_compatible].sort_values(
        ["pr_auc_mean", "f1_phishing_mean"], ascending=False).iloc[0]
    if best_e2.model != "catboost":
        raise ValueError("Week 6 E2 Train CV selection differs")
    params = pd.read_csv(TABLES/"week6/parameters.csv")
    depth = json.loads(params.loc[params.model.eq("catboost") & params.context.eq("full_train"),
                                  "parameters"].item())["depth"]
    e1 = list(CANDIDATE_FEATURES)
    e2 = list(E2_FEATURES)
    reference = load_reference()
    if reference.sha256 != read_json(TABLES/"week6/teacher_selection.json")["reference"]["sha256"]:
        raise ValueError("CatBoost reference differs from historical E2 v1")
    X = raw_frame(train.url.tolist(), reference)
    validation = core_split("val")
    X_val = raw_frame(validation.url.tolist(), reference)
    recipes = [
        ("dummy_e1", build_dummy_baseline(), e1,
         "Week 4 fixed most-frequent reference", "E1 lexical features", False),
        ("lr_balanced_e1", build_logistic_baseline(class_weight="balanced"), e1,
         "Highest phishing F1 among Week 4 LR configurations on Train Group CV",
         "E1 lexical features, StandardScaler fitted on Train", False),
        ("catboost_e2", CatBoostClassifier(
            depth=depth, iterations=200, learning_rate=0.05, loss_function="Logloss",
            l2_leaf_reg=3.0, thread_count=1, random_seed=42, verbose=False,
            allow_writing_files=False, use_best_model=False), e2,
         "Highest mean AP among Week 6 E2 models on Train Group CV, full-Train depth from Group CV",
         "Raw URL to E2 v1 with the frozen brand reference", True),
    ]
    CONTROL_DIR.mkdir(parents=True, exist_ok=True)
    models = []
    for name, estimator, cols, selection, preprocessing, catboost in recipes:
        started = perf_counter()
        estimator.fit(X[cols], train.target)
        fit_seconds = perf_counter() - started
        params = estimator.get_params(deep=False) if catboost or name == "dummy_e1" else {
            key: value.get_params(deep=False) for key, value in estimator.named_steps.items()
        }
        path = CONTROL_DIR / f"{name}.joblib"
        joblib.dump(estimator, path, compress=3)
        models.append(model_record(name, f"{name}-train-refit-v1", path, 0.5, "estimator.predict",
                                   selection, preprocessing, cols, params))
        models[-1].update(fit_seconds=fit_seconds, fit_scope="official_train_core",
                          operating_point_scope="historical_default")
        if catboost:
            old = pd.read_csv(TABLES/"week6/validation_predictions.csv.gz")
            old = old.loc[old.model.eq("catboost")].set_index("id").loc[validation.id]
            np.testing.assert_array_equal(old.true_label, validation.target)
            scores = estimator.predict_proba(X_val[cols])[:, 1]
            models[-1]["validation_score_max_abs_delta_vs_archive"] = float(np.max(np.abs(scores-old.score)))
            models[-1]["validation_label_disagreements_vs_archive"] = int(
                np.count_nonzero(estimator.predict(X_val[cols]) != old.predicted_label))
    return models


def freeze(research):
    if FREEZE.exists() or (OUT/"predictions.csv.gz").exists():
        raise FileExistsError("This Official Test evaluation already has a freeze")
    train = frozen_train()
    _, bronze_ids = student_bronze_ids(research)
    teacher = load_released_teacher(ROOT).candidate
    v2_path = ROOT/"configs/teacher_lock.json"
    v2_lock = read_json(v2_path)
    stack_meta = read_json(TABLES/"stacking/candidate/metadata.json")
    v1_path = ROOT/"configs/week6_teacher_lock.json"
    v1_lock = read_json(v1_path)
    v1 = load_teacher(ROOT, v1_lock)
    old_meta = read_json(TABLES/"teacher_release/metadata.json")
    student_manifest = read_json(ARTIFACT/MANIFEST_FILE)
    load_student()
    model_records = [
        model_record("teacher_v2", v2_lock["model_version"], ROOT/v2_lock["bundle"]["path"],
                     teacher.threshold, "score >= threshold", "Released Train Group CV selection",
                     "Canonical char TF-IDF (2–5), raw E2 v1, scaled two-score meta logistic regression",
                     dict(text="canonical-reference-v1 char TF-IDF", numeric=list(E2_FEATURES),
                          meta=["svm_margin", "hist_positive_score"]),
                     dict(svm=teacher.model.bases["svm"].named_steps["model"].get_params(deep=False),
                          hist=stack_meta["hist_parameters"],
                          meta=teacher.model.meta.named_steps["lr"].get_params(deep=False),
                          meta_scale=stack_meta["params"]["scale"])),
        model_record("student_int8", student_manifest["model_version"], ARTIFACT/MODEL_FILE,
                     student_manifest["threshold"], student_manifest["decision_rule"],
                     "Released Student with OOF-selected int8 operating point",
                     "Canonical text plus whitespace collapse, TF-IDF (3–5), int8 first weight",
                     dict(tfidf_terms=4096, hidden_units=64),
                     student_manifest["training"], score_kind=student_manifest["score_kind"]),
        model_record("teacher_v1", V1_VERSION, ROOT/v1_lock["bundle"]["path"],
                     v1_lock["threshold"], v1_lock["decision_rule"],
                     "Previous text-only Teacher release selected from Train Group CV",
                     "Unmodified raw string, char TF-IDF (3–5), LinearSVC",
                     dict(text="raw-char-3-5-v1", vocabulary_size=len(v1.pipeline.named_steps["tfidf"].vocabulary_)),
                     dict(tfidf=old_meta["vectorizer_parameters"], svm=old_meta["classifier_parameters"]),
                     score_kind=v1_lock["score_kind"]),
    ]
    model_records[0]["operating_point_scope"] = v2_lock["operating_point_scope"]
    model_records[1]["operating_point_scope"] = student_manifest["operating_point"]["scope"]
    model_records[2]["operating_point_scope"] = v1_lock["operating_point_scope"]
    model_records.extend(freeze_controls(train))
    inputs = [
        *[SPLITS/f"url_{part}.csv" for part in ["train", "val", "test"]], v2_path, v1_path,
        ROOT/"configs/teacher_v2_candidate_lock.json", ROOT/"configs/baseline.toml",
        ARTIFACT/MANIFEST_FILE, TABLES/"04_cv_summary.csv", TABLES/"stacking/train_ids.csv.gz",
        TABLES/"week6/comparison.csv", TABLES/"week6/parameters.csv",
        TABLES/"week6/teacher_selection.json", TABLES/"week6/validation_predictions.csv.gz",
        TABLES/"stacking/candidate/metadata.json", TABLES/"teacher_release/metadata.json",
        ROOT/"src/phishguard_vn/resources/brand_reference_v1.csv", Path(__file__),
        *[ROOT/"scripts"/name for name in ("prepare_android_mlp.py", "ml_evidence_data.py")],
        *[ROOT/"src/phishguard_vn"/name for name in ("teacher.py", "released_teacher.py",
            "stacking_candidate.py", "stacking.py", "brand_features.py", "features.py", "url_parser.py",
            "modeling.py", "data.py")],
    ]
    OUT.mkdir(parents=True, exist_ok=True)
    write_json(FREEZE, dict(
        source_main=git_revision("origin/main"), evaluation_code_commit=git_revision("HEAD"),
        frozen_at=datetime.now(timezone.utc).isoformat(), test_score_access_before_freeze=False,
        models=model_records, inputs=[file_record(f) for f in inputs],
        class_mapping=LABEL_MAP, metrics=METRICS, environment=environment(LIBRARIES),
        train_core_ids_sha256=id_hash(train.id), brand_reference_sha256=teacher.reference.sha256,
        student_bronze_ids_sha256=id_hash(bronze_ids), student_research_revision=student_manifest["research_revision"],
        evaluation_cohort="All official Test gold/silver rows with known labels. "
                          "Keep invalid rows in the coverage denominator, never assign a prediction.",
        excluded_tier="Bronze labels are outside the benchmark protocol; retain their counts in the cohort audit.",
        invalid_policy="Apply the same released URL validator and require a registrable domain. "
                       "Canonicalization must succeed and all E2 features must be finite. "
                       "Keep reasons by row. Unexpected scorer failures invalidate the evaluation run.",
        overlap_policy="Keep the official cohort. If fitting Core, validation Core or Student's actual Bronze "
                       "overlap by ID, raw URL, canonical URL, or registrable domain, also calculate all "
                       "metrics on the common pre-specified disjoint subset. Report both scopes.",
        tie_policy="Use native model decision rules recorded above. AP is average_precision_score, "
                   "the precision weighted by increments of recall. ROC/PR use real scores.",
    ))
    print(f"Frozen protocol SHA256 {sha256(FREEZE)}", flush=True)


def verified_freeze():
    frozen = read_json(FREEZE)
    records = frozen["inputs"] + [item["artifact"] for item in frozen["models"]]
    if any(file_record(ROOT/item["path"]) != item for item in records):
        raise ValueError("A frozen model, dataset or source input changed")
    if environment(LIBRARIES)["versions"] != frozen["environment"]["versions"]:
        raise ValueError("Evaluation library versions differ from the registered environment")
    return frozen


def url_facts(value):
    parsed = parse_url(value)
    reason, canonical = "", ""
    if not parsed.is_valid or not parsed.registrable_domain:
        reason = parsed.error_reason or "no_registrable_domain"
    else:
        try:
            validate_urls([value])
            canonical = canonical_url(value)
        except (TypeError, ValueError) as exc:
            reason = str(exc)
    # parse_url's fields only describe the URL as text. No network resolution.
    return (parsed.registrable_domain or "", canonical, reason, parsed.hostname or "",
            parsed.is_ip, parsed.path, parsed.query, bool(SCHEME_RE.match(value)))


def with_url_facts(frame):
    facts = [url_facts(value) for value in frame.url]
    columns = ["registrable_domain", "canonical", "invalid_reason", "host", "is_ip",
               "parsed_path", "parsed_query", "explicit_scheme"]
    return frame.join(pd.DataFrame(facts, columns=columns, index=frame.index))


def duplicates(frame, column):
    values = frame[column]
    counts = values[values.ne("")].value_counts()
    repeated = counts[counts.gt(1)]
    return dict(values=len(repeated), extra_rows=int((repeated - 1).sum()), rows=int(repeated.sum()))


def build_cohort(research, frozen):
    test = with_url_facts(read_split("test"))
    train = with_url_facts(read_split("train"))
    val = with_url_facts(read_split("val"))
    _, selected_bronze = student_bronze_ids(research)
    if id_hash(selected_bronze) != frozen["student_bronze_ids_sha256"]:
        raise ValueError("Bronze audit differs from frozen Student")
    if test.id.eq("").any() or not test.id.is_unique:
        raise ValueError("Cannot align Official Test scores with missing or repeated IDs")
    test["core"] = test.tier.isin(CORE_TIERS)
    if not test.loc[test.core, "label"].isin(LABEL_MAP).all():
        raise ValueError("Unknown core Test labels")
    test["classified_input"] = test.core & test.invalid_reason.eq("")
    test["seen_in_fit_or_val"] = False
    test["ground_truth"] = test.label.map(LABEL_MAP).where(test.core).astype("Int64")
    parts = {"official_train_all_tiers": train, "official_validation_all_tiers": val,
             "fit_core_train": train.loc[train.id.isin(frozen_train().id)],
             "official_validation_core": val.loc[val.tier.isin(CORE_TIERS)],
             "student_fitted_bronze": train.set_index("id", drop=False).loc[selected_bronze]}
    if id_hash(parts["fit_core_train"].id.sort_values()) != frozen["train_core_ids_sha256"]:
        raise ValueError("Fit-side audit differs from frozen core Train")
    overlap = []
    keys = ["id", "url", "canonical", "registrable_domain"]
    for name, against in parts.items():
        for key in keys:
            values = set(against[key]) - {""}
            matches = test[key].isin(values)
            if name in {"fit_core_train", "official_validation_core", "student_fitted_bronze"}:
                test["seen_in_fit_or_val"] |= matches
            for cohort, mask in [("raw_split", np.ones(len(test), dtype=bool)),
                                  ("gold_silver", test.core), ("scorable_core", test.classified_input)]:
                member = test.loc[mask, key]
                subset = member.loc[member.isin(values)]
                overlap.append(dict(against=name, test_scope=cohort, key=key,
                                    unique_overlap=int(subset.nunique()), test_rows_affected=len(subset)))
    test["eligible_unseen_domain"] = test.core & ~test.seen_in_fit_or_val
    test["url_format"] = np.where(test.explicit_scheme, "explicit_scheme", "implicit_scheme")
    test["url_type"] = np.select(
        [test.is_ip, test.parsed_query.ne(""), ~test.parsed_path.isin(["", "/"])],
        ["ip_literal", "query", "path"], default="host_only")
    test["host_defanged"] = (test.host.str.replace(".", "[.]", regex=False)
                               .str.replace(":", "[:]", regex=False))
    audit = dict(
        rows=len(test), core_rows=int(test.core.sum()), scored_input_rows=int(test.classified_input.sum()),
        disjoint_core_rows=int(test.eligible_unseen_domain.sum()), actual_bronze_fit_rows=len(selected_bronze),
        training_class_support=parts["fit_core_train"].label.value_counts().to_dict(),
        validation_core_class_support=parts["official_validation_core"].label.value_counts().to_dict(),
        test_core_class_support=test.loc[test.core, "label"].value_counts().to_dict(),
        scorable_core_class_support=test.loc[test.classified_input, "label"].value_counts().to_dict(),
        raw_test_tiers=test.tier.value_counts().to_dict(), raw_test_channels=test.channel.value_counts().to_dict(),
        duplicate_keys={name: {key: duplicates(frame, key) for key in keys}
                        for name, frame in [("raw_split", test), ("core", test.loc[test.core])]},
        core_invalid_reasons=test.loc[test.core & ~test.classified_input, "invalid_reason"]
                                .value_counts().to_dict(),
    )
    return test, audit, overlap


def ratio(numerator, denominator):
    return numerator / denominator if denominator else np.nan


def measure(y, pred, scores, eligible_y):
    y, pred, scores = map(np.asarray, (y, pred, scores))
    if y.shape != pred.shape or pred.shape != scores.shape or not np.isfinite(scores).all():
        raise ValueError("Invalid scored rows")
    tp = int(np.sum((y == 1) & (pred == 1)))
    tn = int(np.sum((y == 0) & (pred == 0)))
    fp = int(np.sum((y == 0) & (pred == 1)))
    fn = int(np.sum((y == 1) & (pred == 0)))
    recall, specificity = ratio(tp, tp+fn), ratio(tn, tn+fp)
    return dict(eligible_rows=len(eligible_y), scored_rows=len(y),
                eligible_benign=int((eligible_y == 0).sum()), eligible_phishing=int((eligible_y == 1).sum()),
                scored_benign=tn+fp, scored_phishing=tp+fn, tp=tp, tn=tn, fp=fp, fn=fn,
                prediction_coverage=ratio(len(y), len(eligible_y)), accuracy=ratio(tp+tn, len(y)),
                balanced_accuracy=(recall+specificity)/2, precision=ratio(tp, tp+fp) if tp+fp else 0.0,
                recall=recall, f1=ratio(2*tp, 2*tp+fp+fn), specificity=specificity,
                fpr=ratio(fp, tn+fp), fnr=ratio(fn, tp+fn),
                average_precision=float(average_precision_score(y, scores)) if tp+fn else np.nan,
                roc_auc=float(roc_auc_score(y, scores)) if tp+fn and tn+fp else np.nan)


def score_test(test, frozen, stage):
    reference = load_released_teacher(ROOT)
    v1 = load_teacher(ROOT, read_json(ROOT/"configs/week6_teacher_lock.json"))
    student = load_student()
    common = test.loc[test.classified_input].drop(columns=list(E2_FEATURES), errors="ignore")
    urls = common.url.tolist()
    X = raw_frame(urls, reference.candidate.reference)
    common = common.join(X[list(E2_FEATURES)].set_axis(common.index))
    common["reference_signal"] = common[BRAND_SIGNALS].gt(0).any(axis=1)
    common["student_tfidf_nonzero"] = [any(
        canonical[start:start+n] in student.indices
        for n in range(3, 6) for start in range(len(canonical)-n+1)
    ) for canonical in common.canonical.map(lambda text: re.sub(r"\s\s+", " ", text))]
    metrics, predictions, pr_data, roc_data = [], [], [], []
    for record in frozen["models"]:
        name = record["model"]
        print(f"Offline scoring {name}", flush=True)
        if name == "teacher_v2":
            scored = pd.DataFrame(reference.predict_batch(urls))
        elif name == "student_int8":
            scored = pd.DataFrame([student.predict(url) for url in urls])
        elif name == "teacher_v1":
            scored = pd.DataFrame(v1.predict_batch(urls))
        else:
            estimator = joblib.load(ROOT/record["artifact"]["path"])  # validated local hash
            features = X[record["feature_schema"]]
            scored = pd.DataFrame(dict(score=estimator.predict_proba(features)[:, 1],
                                       class_id=estimator.predict(features)))
        scored.index = common.index
        common["score"] = scored.score
        common["prediction"] = scored.class_id.astype(int)
        header = {key: record[key] for key in ("model", "version", "threshold", "decision_rule", "score_kind")}
        eligible = test.loc[test.core, ["id", "ground_truth", "invalid_reason", "eligible_unseen_domain"]]
        pred_table = eligible.join(common[["score", "prediction"]])
        predictions.append(pred_table.assign(**header).rename(columns={"ground_truth": "y_true"}))
        cohorts = [("official_test_core", common, eligible)]
        if not eligible.eligible_unseen_domain.all():
            cohorts.append(("official_test_disjoint", common.loc[common.eligible_unseen_domain],
                            eligible.loc[eligible.eligible_unseen_domain]))
        for scope, rows, population in cohorts:
            entry = dict(**header, scope=scope)
            y, pred, scores = rows.ground_truth.astype(int), rows.prediction, rows.score
            metrics.append({**entry, **measure(y, pred, scores, population.ground_truth)})
            if y.nunique() == 2:
                precision, recall, thresholds = precision_recall_curve(y, scores)
                fpr, tpr, roc_thresholds = roc_curve(y, scores, drop_intermediate=False)
                pr_data.append(pd.DataFrame(dict(precision=precision, recall=recall,
                                                  score_threshold=np.r_[thresholds, np.nan])).assign(**entry))
                roc_data.append(pd.DataFrame(dict(fpr=fpr, tpr=tpr,
                    score_threshold=np.where(np.isfinite(roc_thresholds), roc_thresholds, np.nan))).assign(**entry))
    metadata = test[["id", "tier", "channel", "source", "ground_truth", "core", "classified_input",
                     "invalid_reason", "eligible_unseen_domain", "url_format", "url_type", "host_defanged"]]
    metadata = metadata.join(common[[*BRAND_SIGNALS, "idna_flag", "susp_token_cnt",
                                    "reference_signal", "student_tfidf_nonzero"]])
    for path, rows in {
        "metrics.csv": pd.DataFrame(metrics), "predictions.csv.gz": pd.concat(predictions),
        "cohort.csv.gz": metadata, "pr_points.csv.gz": pd.concat(pr_data), "roc_points.csv.gz": pd.concat(roc_data),
    }.items():
        compression = {"method": "gzip", "mtime": 0} if path.endswith(".gz") else None
        rows.to_csv(stage/path, index=False, lineterminator="\n", compression=compression)
    return dict(finite_e2_rows=len(common), e2_feature_count=len(E2_FEATURES),
                student_nonzero_tfidf_rows=int(common.student_tfidf_nonzero.sum()),
                student_zero_vector_rows=int((~common.student_tfidf_nonzero).sum()),
                rows_with_reference_signal=int(common.reference_signal.sum()))


def evaluate(research):
    if (OUT/"evaluation.json").exists():
        raise FileExistsError("The final evaluation already exists. Verify its saved predictions instead.")
    frozen = verified_freeze()
    started = datetime.now(timezone.utc).isoformat()
    test, audit, overlap = build_cohort(research, frozen)
    with TemporaryDirectory(dir=OUT, prefix=".evaluating-") as directory:
        stage = Path(directory)
        coverage = score_test(test, frozen, stage)
        write_json(stage/"data_audit.json", {**audit, "feature_coverage": coverage})
        pd.DataFrame(overlap).to_csv(stage/"overlap.csv", index=False, lineterminator="\n")
        outputs = {f.name: sha256(f) for f in sorted(stage.iterdir())}
        write_json(stage/"evaluation.json", dict(
            official_test_evaluated=True, started=started, finished=datetime.now(timezone.utc).isoformat(),
            freeze_sha256=sha256(FREEZE), output_sha256=outputs,
            gold_silver_scope_independent_of_recorded_fit_and_validation_domains=(
                audit["disjoint_core_rows"] == audit["core_rows"]),
            scored_scope="Official Test, offline Python reference inference",
        ))
        for name in [*outputs, "evaluation.json"]:
            (stage/name).replace(OUT/name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=["freeze", "evaluate"])
    parser.add_argument("--research-root", required=True, type=Path)
    args = parser.parse_args()
    with threadpool_limits(limits=1):
        if args.stage == "freeze":
            freeze(args.research_root.resolve())
        else:
            evaluate(args.research_root.resolve())


if __name__ == "__main__":
    main()
