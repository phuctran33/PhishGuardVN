"""Verify frozen predictions, cohort isolation, replay logs and model parameter counts."""
import argparse
from datetime import datetime
import json
from pathlib import Path
import subprocess

import numpy as np
import pandas as pd
from sklearn.metrics import (
    accuracy_score, average_precision_score, balanced_accuracy_score, confusion_matrix,
    f1_score, precision_score, recall_score, roc_auc_score,
)

from evaluate_official_test import FREEZE, OUT as TEST, verified_freeze
from ml_evidence_data import (
    FIGURES, ROOT, TABLES, core_split, id_hash, read_json, read_split, sha256,
    student_bronze_ids, write_json,
)
from phishguard_vn.stacking import canonical_url
from phishguard_vn.url_parser import parse_url


EVIDENCE = TABLES/"ml_evidence"


def verify_test(research):
    freeze = verified_freeze()
    evaluation = read_json(TEST/"evaluation.json")
    assert sha256(FREEZE) == evaluation["freeze_sha256"]
    assert datetime.fromisoformat(freeze["frozen_at"]) < datetime.fromisoformat(evaluation["started"])
    rel = str(FREEZE.relative_to(ROOT))
    registered = subprocess.check_output(
        ["git", "log", "-1", "--diff-filter=A", "--format=%H", "--", rel], cwd=ROOT, text=True).strip()
    assert subprocess.check_output(["git", "show", f"{registered}:{rel}"], cwd=ROOT) == FREEZE.read_bytes()
    for name, digest in evaluation["output_sha256"].items():
        assert sha256(TEST/name) == digest, name

    eligible = core_split("test").set_index("id")
    cohort = pd.read_csv(TEST/"cohort.csv.gz").set_index("id")
    test = read_split("test")
    assert set(cohort.index) == set(test.id) and cohort.index.is_unique
    assert set(cohort.index[cohort.core]) == set(eligible.index)
    audit = read_json(TEST/"data_audit.json")
    assert audit["test_core_class_support"] == eligible.label.value_counts().to_dict()
    train, val = core_split("train"), core_split("val")
    _, selected = student_bronze_ids(research)
    bronze = read_split("train").set_index("id", drop=False).loc[selected]
    bronze["registrable_domain"] = bronze.url.map(lambda value: parse_url(value).registrable_domain)
    fitting = pd.concat([train, val, bronze])
    assert id_hash(bronze.id) == freeze["student_bronze_ids_sha256"]
    overlap = {}
    for key in ["id", "url", "registrable_domain"]:
        test_values = eligible.index if key == "id" else eligible[key]
        overlap[key] = len(set(test_values).intersection(fitting[key]))
    overlap["canonical"] = len(set(eligible.url.map(canonical_url)) & set(fitting.url.map(canonical_url)))
    assert not any(overlap.values())
    assert evaluation["gold_silver_scope_independent_of_recorded_fit_and_validation_domains"]

    predictions = pd.read_csv(TEST/"predictions.csv.gz")
    metrics = pd.read_csv(TEST/"metrics.csv")
    curve_pr = pd.read_csv(TEST/"pr_points.csv.gz")
    curve_roc = pd.read_csv(TEST/"roc_points.csv.gz")
    assert len(predictions) == len(freeze["models"])*len(eligible)
    assert len(metrics) == len(freeze["models"])
    for model in freeze["models"]:
        name = model["model"]
        group = predictions.loc[predictions.model.eq(name)].set_index("id")
        assert group.index.is_unique and set(group.index) == set(eligible.index)
        np.testing.assert_array_equal(group.y_true, eligible.loc[group.index, "target"])
        scored = group.dropna(subset=["prediction"])
        y, pred, score = scored.y_true, scored.prediction, scored.score
        row = metrics.loc[metrics.model.eq(name)].iloc[0]
        threshold = model["threshold"]
        assert np.isclose(row.threshold, threshold, atol=1e-15, rtol=0)
        if model["decision_rule"] == "score >= threshold":
            np.testing.assert_array_equal(pred, score.ge(threshold))
        else:
            # For native estimator rules inspect every non-tied row.
            mask = score.ne(threshold)
            np.testing.assert_array_equal(pred[mask], score[mask].gt(threshold))
        if model["score_kind"] != "decision_function":
            assert score.between(0, 1).all()
        tn, fp, fn, tp = confusion_matrix(y, pred, labels=[0, 1]).ravel()
        assert [row.tn, row.fp, row.fn, row.tp] == [tn, fp, fn, tp]
        assert row.eligible_rows == len(group) and row.scored_rows == len(scored)
        assert [row.eligible_benign, row.eligible_phishing] == [int(group.y_true.eq(i).sum()) for i in [0, 1]]
        assert row.scored_benign == tn+fp and row.scored_phishing == tp+fn
        pr = curve_pr.loc[curve_pr.model.eq(name)]
        roc = curve_roc.loc[curve_roc.model.eq(name)]
        check = dict(
            accuracy=accuracy_score(y, pred), balanced_accuracy=balanced_accuracy_score(y, pred),
            precision=precision_score(y, pred, zero_division=0), recall=recall_score(y, pred),
            f1=f1_score(y, pred), specificity=recall_score(y, pred, pos_label=0),
            prediction_coverage=len(scored)/len(group), average_precision=average_precision_score(y, score),
            roc_auc=roc_auc_score(y, score), fpr=fp/(fp+tn), fnr=fn/(fn+tp),
        )
        for key, val in check.items():
            np.testing.assert_allclose(row[key], val, rtol=0, atol=1e-12, err_msg=f"{name}/{key}")
        np.testing.assert_allclose(-np.diff(pr.recall) @ pr.precision.to_numpy()[:-1], row.average_precision,
                                   rtol=0, atol=1e-12)
        np.testing.assert_allclose(np.trapezoid(roc.tpr.to_numpy(), roc.fpr.to_numpy()), row.roc_auc,
                                   rtol=0, atol=1e-12)
    return dict(cohort_rows=len(test), core_rows=len(eligible), evaluated_models=len(freeze["models"]),
                prediction_rows=len(predictions), overlap_against_fitting_or_val=overlap,
                freeze_commit=registered, test_inference_repeated=False)


def verify_historical():
    """Read existing predictions without fitting. AP and confusion checks use sklearn."""
    results = {}
    for stage, stem, key in [("e1_e2", "06_", "candidate"), ("week6", "week6/", "model")]:
        metrics = pd.read_csv(TABLES/(stem+"cv_metrics.csv"))
        preds = pd.read_csv(TABLES/(stem+"oof_predictions.csv.gz"))
        for row in metrics.to_dict("records"):
            block = preds.loc[preds[key].eq(row[key]) & preds.fold_id.eq(row["fold_id"])]
            _check_history_metrics(row, block.true_label, block.predicted_label, block.score, "pr_auc")
        results[stage] = len(metrics)
    url_tables = TABLES/"url_research"
    checked = 0
    for file in sorted(url_tables.glob("*_folds.csv")):
        stem = file.name.removesuffix("_folds.csv")
        scores = pd.read_csv(url_tables/f"{stem}_oof.csv.gz")
        for row in pd.read_csv(file).to_dict("records"):
            block = scores.loc[scores.fold.eq(row["fold"])]
            _check_history_metrics(row, block.y_true, block.prediction, block.score, "ap")
            checked += 1
    results["url_research_outer_folds"] = checked
    stacks = TABLES/"stacking"
    checked = 0
    for file in sorted(stacks.glob("*_outer[012].json")):
        rows = pd.read_csv(stacks/f"{file.stem}_oof.csv.gz")
        _check_history_metrics(read_json(file)["native"], rows.y_true, rows.prediction, rows.score, "ap")
        checked += 1
    results["stacking_outer_folds"] = checked
    return results


def _check_history_metrics(record, y, pred, score, ap):
    assert set(y) == {0, 1}
    tn, fp, fn, tp = confusion_matrix(y, pred, labels=[0, 1]).ravel()
    assert [record["tn"], record["fp"], record["fn"], record["tp"]] == [tn, fp, fn, tp]
    np.testing.assert_allclose(record[ap], average_precision_score(y, score), rtol=0, atol=1e-12)


def verify_replays():
    folder = TABLES/"learning_curves"
    catalog = pd.read_csv(EVIDENCE/"architecture.csv", dtype={"context": str})
    count, observations = 0, 0
    for metadata in sorted(folder.glob("*.json")):
        manifest = read_json(metadata)
        table = pd.read_csv(metadata.with_suffix(".csv"), dtype={"context": str})
        assert sha256(metadata.with_suffix(".csv")) == manifest["metrics_sha256"]
        assert manifest["scope"] == "diagnostic_replay"
        for run in manifest["runs"]:
            rows = table.loc[table.model.eq(run["model"]) & table.context.eq(run["context"])]
            conditioning = ["train_", "validation_"]
            for prefix in conditioning:
                assert rows[prefix+"ap"].between(0, 1).all()
                assert rows[prefix+"accuracy"].between(0, 1).all()
                assert rows[prefix+"loss"].ge(0).all()
            assert np.isfinite(rows.train_seconds).all() and rows.train_seconds.ge(0).all()
            assert np.isfinite(rows.learning_rate).all() and rows.learning_rate.gt(0).all()
            if metadata.stem == "student":
                assert rows.step.to_list() == [1, *range(32, run["steps"]+1, 32)]
                parameter_count = sum(np.prod(shape) for shape in run["parameter_shapes"].values())
            else:
                assert rows.epoch.to_list() == list(range(1, run.get("epochs", run.get("epochs_completed"))+1))
                if metadata.stem.startswith("mlp"):
                    layers = run["architecture"]
                    parameter_count = sum((a+1)*b for a, b in zip(layers[:-1], layers[1:], strict=True))
                else:
                    parameter_count = sum(np.prod(shape) for shape in
                                          json.loads(run["parameter_tensors_json"]).values())
            arch = catalog.loc[catalog.model.eq(run["model"]) & catalog.context.eq(run["context"])].iloc[0]
            assert arch.total_parameters == run["total_parameters"] == parameter_count
            count += 1
            observations += len(rows)
    assert count == 41
    return dict(fit_runs=count, metric_observations=observations)


def verify_quantization():
    folder = TABLES/"student_kd"
    metadata = read_json(folder/"quantization_validation.json")
    values = pd.read_csv(folder/"quantization_validation_predictions.csv.gz")
    for record in metadata["runs"]:
        scope = record["vocabulary_scope"]
        # The CSV writer emits the shortest round-tripping decimal for float32.
        fp32 = values[f"{scope}_float32_score"].astype(np.float32)
        int8 = values[f"{scope}_int8_score"]
        errors = (fp32-int8).abs()
        np.testing.assert_allclose(errors.mean(), record["mean_abs_score_error"], rtol=0, atol=1e-12)
        np.testing.assert_allclose(errors.max(), record["max_abs_score_error"], rtol=0, atol=1e-12)
        for key, scores in [("float32", fp32), ("int8", int8)]:
            y = values.y_true
            np.testing.assert_allclose(average_precision_score(y, scores), record[key+"_ap"], atol=1e-12, rtol=0)
            tn, fp, fn, tp = confusion_matrix(y, scores.ge(metadata["threshold"]), labels=[0, 1]).ravel()
            assert [record[f"{key}_{item}"] for item in ("tn", "fp", "fn", "tp")] == [tn, fp, fn, tp]
        assert np.count_nonzero(int8.ge(metadata["threshold"]) != fp32.ge(metadata["threshold"])) == (
            record["decision_differences"])
    return dict(validation_rows=len(values), validation_replays=len(metadata["runs"]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--research-root", type=Path, required=True)
    args = parser.parse_args()
    result = dict(official_test=verify_test(args.research_root.resolve()), historical=verify_historical(),
                  learning_curves=verify_replays(), quantization=verify_quantization())
    figures = read_json(EVIDENCE/"figure_sha256.json")
    for path, digest in figures.items():
        assert sha256(FIGURES/path) == digest, path
    result["figures_verified"] = len(figures)
    write_json(EVIDENCE/"verification.json", result)
    print(result)


if __name__ == "__main__":
    main()
