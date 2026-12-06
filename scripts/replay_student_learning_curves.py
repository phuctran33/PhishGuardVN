"""Replay archived fold-safe Student training and verify quantization evidence."""
import argparse
import gzip
import importlib.util
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from time import perf_counter

import numpy as np
import pandas as pd
from scipy.sparse import vstack
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.metrics import average_precision_score, confusion_matrix
from threadpoolctl import threadpool_limits

from ml_evidence_data import (
    TABLES, check_disjoint, core_split, environment, frozen_train, id_hash,
    read_json, read_split, sha256, student_bronze_ids, write_json,
)
from phishguard_vn.released_teacher import load_released_teacher
from phishguard_vn.url_parser import parse_url
from prepare_android_mlp import (
    ALPHA, ARTIFACT, EXTRA, EXTRA_WEIGHT, MANIFEST_FILE, MODEL_FILE, REFERENCE_REV,
    ROOT, SEED, encode_model, json_bytes, load_student, student_text,
)
from replay_ml_learning_curves import classification_metrics


OUT = TABLES / "student_kd"
CURVES = TABLES / "learning_curves"
PATCH = Path(__file__).with_name("kd_bronze_observer.patch")


def archived_fit(research, staging):
    original = research/"scripts/kd_bronze_neural.py"
    copy = staging/"kd_bronze_neural_observed.py"
    subprocess.run(["patch", "-s", "-o", str(copy), str(original), str(PATCH)], check=True, cwd=staging)
    spec = importlib.util.spec_from_file_location("kd_bronze_neural_observed", copy)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def checked_data(folder, manifest, name):
    path = folder/name
    if sha256(path) != manifest["output_sha256"][name]:
        raise ValueError(f"Historical study result changed: {name}")
    return pd.read_csv(path)


def utf8_tokens(texts, limit):
    tokens = np.zeros((len(texts), limit), dtype=np.uint16)
    for row, text in zip(tokens, texts, strict=True):
        raw = np.frombuffer(text.encode("utf-8")[:limit], dtype=np.uint8)
        row[:len(raw)] = raw.astype(np.uint16) + 1
    return tokens


def objective(scores, q, weight):
    bounded = np.clip(scores.astype(float), 1e-15, 1-1e-15)
    return float(np.average(-q*np.log(bounded) - (1-q)*np.log1p(-bounded), weights=weight))


def train_observed(module, name, context, family, profile, seed, fitting, held, bronze,
                   soft, bronze_soft, alpha, vectorizer, byte_limit=128):
    check_disjoint(fitting, held)
    if set(held.registrable_domain) & set(bronze.registrable_domain):
        raise ValueError("Student Bronze overlaps the diagnostic holdout")
    print(f"Student replay {name} {context}", flush=True)
    y_train, y_held = fitting.target.to_numpy(), held.target.to_numpy()
    text_fit = fitting.url.map(student_text)
    text_held = held.url.map(student_text)
    text_bronze = bronze.url.map(student_text)
    if family == "sparse_mlp":
        X = vectorizer.fit_transform(text_fit)
        X_held = vectorizer.transform(text_held)
        X_all = vstack([X, vectorizer.transform(text_bronze)], format="csr") if len(bronze) else X
    else:
        X = utf8_tokens(text_fit, byte_limit)
        X_held = utf8_tokens(text_held, byte_limit)
        X_all = np.concatenate([X, utf8_tokens(text_bronze, byte_limit)])
    q = np.r_[(1-alpha)*y_train + alpha*soft, bronze_soft]
    weight = np.ones(len(q))
    if len(bronze):
        weight[len(fitting):] = EXTRA_WEIGHT * len(fitting) / len(bronze)
    if not np.isfinite(q).all() or ((q < 0) | (q > 1)).any():
        raise ValueError("Invalid soft targets")
    history = []
    started = perf_counter()
    threshold = 0.5

    def after_step(model, step):
        nonlocal started
        if step != 1 and step % 32 and step != module.TRAINING["steps"]:
            return
        elapsed = perf_counter() - started
        scores = model.score(X_all)
        train_metrics = classification_metrics(y_train, scores[:len(y_train)])
        val_metrics = classification_metrics(y_held, model.score(X_held))
        history.append(dict(model=name, context=str(context), step=step,
                            validation_scope="official_validation" if context == "full_train" else "train_group_cv",
                            train_seconds=elapsed, learning_rate=module.TRAINING["learning_rate"],
                            training_objective_loss=objective(scores, q, weight),
                            **{"train_" + key: val for key, val in train_metrics.items()},
                            **{"validation_" + key: val for key, val in val_metrics.items()}))
        started = perf_counter()

    model = module.fit_neural(family, profile, X_all, q, weight, seed, after_step=after_step)
    runs = dict(model=name, context=str(context), family=family, profile=profile, seed=seed, alpha=alpha,
                train_support=len(fitting), validation_support=len(held), bronze_rows=len(bronze),
                train_phishing=int(fitting.target.sum()), validation_phishing=int(held.target.sum()),
                core_ids_sha256=id_hash(fitting.id), validation_ids_sha256=id_hash(held.id),
                bronze_ids_sha256=id_hash(bronze.id), teacher_core_score_mean=float(soft.mean()) if alpha else None,
                teacher_bronze_score_mean=float(bronze_soft.mean()) if len(bronze) else None,
                bronze_weight=float(weight[-1]) if len(bronze) else None, monitoring_threshold=threshold,
                input_width=X.shape[1], total_parameters=sum(x.size for x in model.parameters.values()),
                parameter_shapes={key: list(val.shape) for key, val in model.parameters.items()},
                parameter_bytes=model.parameter_bytes, train_seconds=sum(row["train_seconds"] for row in history),
                **module.TRAINING)
    return model, model.score(X_held), history, runs


def paired_metrics(y, float_score, compact_score, threshold):
    err = np.abs(float_score - compact_score)
    result = dict(rows=len(y), mean_abs_score_error=float(err.mean()), max_abs_score_error=float(err.max()),
                  p95_abs_score_error=float(np.quantile(err, .95)),
                  decision_differences=int(np.count_nonzero((float_score >= threshold) !=
                                                            (compact_score >= threshold))),
                  decision_agreement=float(np.mean((float_score >= threshold) == (compact_score >= threshold))))
    for name, scores in [("float32", float_score), ("int8", compact_score)]:
        tn, fp, fn, tp = confusion_matrix(y, scores >= threshold, labels=[0, 1]).ravel()
        result.update({f"{name}_{key}": int(value) for key, value in zip(
            ["tn", "fp", "fn", "tp"], [tn, fp, fn, tp], strict=True)})
        result[f"{name}_ap"] = float(average_precision_score(y, scores))
    result["ap_delta_int8_minus_float32"] = result["int8_ap"] - result["float32_ap"]
    return result


def archive_quantization(folder, provenance, train, threshold):
    score_rows = checked_data(folder, provenance, "mlp_compression_oof.csv.gz")
    sizes = checked_data(folder, provenance, "mlp_compression.csv").set_index(["fold", "seed", "encoding"])
    reports = []
    for (fold, seed), rows in score_rows.groupby(["fold_id", "seed"]):
        expected = train.loc[train.fold_id.eq(fold)].set_index("id")
        scores = rows.pivot(index="id", columns="encoding", values="score").loc[expected.index]
        for encoding in ["float32", "int8"]:
            aligned = rows.loc[rows.encoding.eq(encoding)].set_index("id").loc[expected.index]
            np.testing.assert_array_equal(aligned.y_true, expected.target)
        record = paired_metrics(expected.target, scores.float32.to_numpy(), scores.int8.to_numpy(), threshold)
        size_float = int(sizes.loc[(fold, seed, "float32"), "package_bytes"])
        size_int8 = int(sizes.loc[(fold, seed, "int8"), "package_bytes"])
        reports.append(dict(fold=int(fold), seed=int(seed), threshold=threshold,
                            float32_package_bytes=size_float, int8_package_bytes=size_int8,
                            package_reduction_fraction=1-size_int8/size_float, **record))
    pd.DataFrame(reports).to_csv(OUT/"quantization_oof.csv", index=False, lineterminator="\n")


def study_folds(research, module, core, bronze, folder, provenance, training):
    extra_scores = checked_data(folder, provenance, "teacher_bronze_scores.csv.gz")
    mlp_oof = checked_data(folder, provenance, "mlp_final_oof.csv.gz")
    byte_oof = checked_data(folder, provenance, "screen_oof.csv.gz")
    settings = provenance["registered_settings"]
    fold_targets = research/"artifacts/student_lightgbm/cv_targets"
    target_meta = read_json(fold_targets/"manifest.json")
    all_history, all_runs = [], []
    for fold in sorted(core.fold_id.unique()):
        fitting, held = core.loc[core.fold_id.ne(fold)], core.loc[core.fold_id.eq(fold)]
        file = fold_targets/f"outer{fold}_fitting_targets.csv.gz"
        frozen = target_meta["folds"][str(fold)]
        fit_targets = pd.read_csv(file).set_index("id")
        if (sha256(file) != target_meta["files_sha256"][file.name]
                or set(fit_targets.index) != set(fitting.id) or not fit_targets.index.is_unique
                or id_hash(fitting.id) != frozen["fitting_ids_sha256"]
                or id_hash(held.id) != frozen["held_ids_sha256"] or frozen["domain_overlap"] != 0):
            raise ValueError("Archived Teacher fit scope does not match the diagnostic split")
        core_target = fit_targets.loc[fitting.id]
        np.testing.assert_array_equal(core_target.target, fitting.target)
        extra = bronze.loc[~bronze.registrable_domain.isin(held.registrable_domain)]
        supplement = extra_scores.loc[extra_scores.fold_id.eq(fold)].sort_values("sample_rank")
        np.testing.assert_array_equal(supplement.id, extra.id)
        y_soft, extra_soft = core_target.teacher_score.to_numpy(), supplement.teacher_score.to_numpy()
        empty = extra.iloc[:0]
        recipes = [
            ("student_mlp_hard", "sparse_mlp", "large", SEED, empty, 0., "sparse_mlp_large_A_0_0_0"),
            ("student_mlp_core_kd", "sparse_mlp", "large", SEED, empty, ALPHA, "sparse_mlp_large_B_0.9_0_0"),
            ("student_mlp_kd", "sparse_mlp", "large", SEED, extra.iloc[:EXTRA], ALPHA,
             training["recipe"]),
            ("student_byte_cnn_small", "byte_cnn", "small", settings["screen_seed"],
             extra.iloc[:settings["screen"]["extra_rows"]], ALPHA, "byte_cnn_small_D_0.9_0.25_2048"),
            ("student_byte_cnn_large", "byte_cnn", "large", settings["screen_seed"],
             extra.iloc[:settings["screen"]["extra_rows"]], ALPHA, "byte_cnn_large_D_0.9_0.25_2048"),
        ]
        for name, family, profile, seed, supplement, alpha, tag in recipes:
            _, scores, history, record = train_observed(
                module, name, fold, family, profile, seed, fitting, held, supplement, y_soft,
                extra_soft[:len(supplement)], alpha, make_vectorizer(settings), settings["byte_limit"])
            archive = mlp_oof if family == "sparse_mlp" else byte_oof
            archived = archive.loc[archive.candidate.eq(tag) & archive.seed.eq(seed) &
                                   archive.fold_id.eq(fold)].set_index("id").loc[held.id]
            np.testing.assert_array_equal(archived.y_true, held.target)
            record.update(end_score_max_abs_delta_vs_archive=float(np.max(np.abs(scores-archived.score))),
                          historical_teacher_sha256=frozen["teacher_model_sha256"],
                          historical_held_score_parity=frozen["held_prediction_parity_max_diff"])
            all_history.extend(history)
            all_runs.append(record)
    return all_history, all_runs


def make_vectorizer(settings):
    return TfidfVectorizer(**{**settings["tfidf"], "ngram_range": tuple(settings["tfidf"]["ngram_range"])})


def full_train_study(module, core, val, bronze, manifest, provenance):
    release = load_released_teacher(ROOT)
    compact = load_student()
    expected = manifest["training"]
    if len(core) != expected["core_rows"] or len(bronze) != expected["bronze_rows"]:
        raise ValueError("Full-Train Student cohort differs")
    valid = val.loc[~val.registrable_domain.isin(bronze.registrable_domain)]
    print("Scoring Core Train and the selected Bronze supplement with released Teacher v2", flush=True)

    def soft_scores(frame):
        urls = frame.url.tolist()
        return np.array([
            row["score"] for offset in range(0, len(urls), 1024)
            for row in release.predict_batch(urls[offset:offset+1024])
        ])

    targets = (soft_scores(core), soft_scores(bronze))
    settings = provenance["registered_settings"]
    archived = (ARTIFACT/MODEL_FILE).read_bytes()
    reopened = json.loads(gzip.decompress(archived))
    released_scores = np.array([compact.score(url) for url in valid.url])
    history, runs, rows = [], [], []
    predictions = dict(id=valid.id, y_true=valid.target, release_int8_score=released_scores)
    for vocab_scope in ["refit_vocabulary", "frozen_release_vocabulary"]:
        vectorizer = make_vectorizer(settings)
        name = "student_mlp_kd"
        if vocab_scope == "frozen_release_vocabulary":
            vectorizer.set_params(vocabulary=compact.indices)
            name = "student_mlp_kd_release_vocab"
        model, float_scores, observed, run = train_observed(
            module, name, "full_train", "sparse_mlp", "large", SEED, core, valid, bronze,
            *targets, ALPHA, vectorizer)
        if vocab_scope == "frozen_release_vocabulary":
            np.testing.assert_allclose(vectorizer.idf_, compact.idf, atol=1e-12, rtol=0)
        payload = encode_model(vectorizer, model.parameters, compact.threshold)
        encoded = gzip.compress(json_bytes(payload), compresslevel=6, mtime=0)
        replay_int8 = type(compact)(payload)
        replay_scores = np.array([replay_int8.score(url) for url in valid.url])
        run.update(teacher="released full-Train Teacher v2", vocabulary_scope=vocab_scope,
                   validation_bronze_domain_exclusions=len(val)-len(valid))
        history.extend(observed)
        runs.append(run)
        rows.append(dict(
            vocabulary_scope=vocab_scope,
            replay_vs_release=dict(
                model_payload_identical=payload == reopened, gzip_byte_identical=encoded == archived,
                vocabulary_identical=payload["terms"] == reopened["terms"],
                vocabulary_terms_symmetric_difference=len(set(payload["terms"]) ^ set(reopened["terms"])),
                quantized_weight_codes_identical=payload["weights_int8_base64"] == reopened["weights_int8_base64"],
                score_max_abs_difference=float(np.max(np.abs(replay_scores-released_scores))),
                decision_differences=int(np.count_nonzero((replay_scores>=compact.threshold) !=
                                                           (released_scores>=compact.threshold)))),
            float32_parameter_bytes=sum(w.nbytes for w in model.parameters.values()),
            replay_gzip_bytes=len(encoded),
            **paired_metrics(valid.target, float_scores, replay_scores, compact.threshold),
        ))
        predictions[f"{vocab_scope}_float32_score"] = float_scores
        predictions[f"{vocab_scope}_int8_score"] = replay_scores
    write_json(OUT/"quantization_validation.json", dict(
        scope="Diagnostic full-Train replays against eligible Official Validation rows. "
              "The fixed-vocabulary replay uses the already released Train-fitted vocabulary to diagnose "
              "cross-platform reproducibility. The release artifact is never rewritten.",
        threshold=compact.threshold, validation_bronze_domain_exclusions=len(val)-len(valid),
        int8_first_weight_bytes=int(compact.codes.nbytes), released_gzip_bytes=len(archived),
        runs=rows,
    ))
    pd.DataFrame(predictions).to_csv(
        OUT/"quantization_validation_predictions.csv.gz", index=False, lineterminator="\n",
        compression={"method":"gzip", "mtime":0})
    return history, runs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--research-root", type=Path, required=True)
    parser.add_argument("--full-train-only", action="store_true", help="Reuse saved diagnostic fold traces")
    args = parser.parse_args()
    research = args.research_root.resolve()
    pool, selected = student_bronze_ids(research)
    folder = research/"reports/tables/student_bronze_kd"
    provenance = read_json(folder/"research_manifest.json")
    manifest = read_json(ARTIFACT/MANIFEST_FILE)
    curve_path = CURVES/"student.csv"
    OUT.mkdir(parents=True, exist_ok=True)
    CURVES.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as directory, threadpool_limits(limits=1):
        module = archived_fit(research, Path(directory))
        if module.TRAINING != manifest["training"]["training"]:
            raise ValueError("Archived optimizer settings differ from the release")
        core = frozen_train()
        bronze = read_split("train").set_index("id", drop=False).loc[pool].reset_index(drop=True)
        bronze["registrable_domain"] = bronze.url.map(lambda url: parse_url(url).registrable_domain)
        if args.full_train_only:
            existing = read_json(curve_path.with_suffix(".json"))
            if (sha256(curve_path) != existing["metrics_sha256"] or
                    sha256(folder/"research_manifest.json") != existing["research_manifest_sha256"] or
                    sha256(PATCH) != existing["observer_patch_sha256"]):
                raise ValueError("Saved fold replay provenance differs")
            table = pd.read_csv(curve_path, dtype={"context": str})
            history = table.loc[table.context.ne("full_train")].to_dict("records")
            runs = [run for run in existing["runs"] if run["context"] != "full_train"]
        else:
            history, runs = study_folds(research, module, core, bronze, folder, provenance, manifest["training"])
        summary, full_runs = full_train_study(
            module, core, core_split("val"), bronze.iloc[:len(selected)], manifest, provenance)
    archive_quantization(folder, provenance, core, manifest["threshold"])
    paired = checked_data(folder, provenance, "mlp_final_paired_ap.csv")
    paired.to_csv(OUT/"historical_kd_effect.csv", index=False, lineterminator="\n")
    pd.DataFrame(history + summary).to_csv(curve_path, index=False, lineterminator="\n")
    write_json(CURVES/"student.json", dict(
        scope="diagnostic_replay", pinned_source_revision=REFERENCE_REV,
        model_source_sha256=provenance["source_sha256"]["kd_bronze_neural.py"],
        observer_patch_sha256=sha256(PATCH), research_manifest_sha256=sha256(folder/"research_manifest.json"),
        environment=environment(["numpy", "scipy", "pandas", "scikit-learn", "threadpoolctl"]),
        archived_outputs={key: provenance["output_sha256"][key] for key in (
            "mlp_final_oof.csv.gz", "screen_oof.csv.gz", "teacher_bronze_scores.csv.gz",
            "mlp_compression.csv", "mlp_compression_oof.csv.gz", "mlp_final_paired_ap.csv")},
        hard_classification_metrics="BCE, accuracy and AP use hard labels on Core fitting or held rows.",
        training_objective="Weighted BCE with q_core=(1-alpha)*hard+alpha*TeacherScore and q_bronze=TeacherScore. "
                           "Bronze weights total 0.25 times Core weights. No Bronze hard labels are used.",
        monitor="After actual optimizer steps 1, 32, 64, ..., 384. Train seconds elapsed between observations "
                "excluding diagnostic scoring. No stopping or threshold selection.",
        metrics_sha256=sha256(curve_path), runs=runs + full_runs,
        derived_study_files_sha256={p.name: sha256(p) for p in sorted(OUT.glob("*")) if p.is_file()},
    ))


if __name__ == "__main__":
    main()
