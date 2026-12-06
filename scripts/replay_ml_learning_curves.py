"""Observe historical neural recipes on their Train/validation partitions."""
import argparse
import json
from pathlib import Path
import os
import subprocess
import sys
from tempfile import TemporaryDirectory
import time
import warnings

import numpy as np
import pandas as pd
from sklearn.exceptions import ConvergenceWarning
from sklearn.metrics import accuracy_score, average_precision_score, log_loss
from sklearn.neural_network import MLPClassifier
from sklearn.preprocessing import StandardScaler
from threadpoolctl import threadpool_limits

from ml_evidence_data import (
    ROOT, SPLITS, TABLES, check_disjoint, core_split, environment, frozen_train,
    id_hash, read_json, sha256, write_json,
)
from phishguard_vn.brand_features import E2_FEATURES, load_reference
from phishguard_vn.features import CANDIDATE_FEATURES
from phishguard_vn.stacking import raw_frame


OUT = TABLES / "learning_curves"
RESEARCH = TABLES / "url_research"
VERSIONS = ["numpy", "scipy", "pandas", "scikit-learn", "threadpoolctl"]
V0_REVISION = "b230fd6ebe33d43b8bd64d2b83653d546156fe1a"


def classification_metrics(y, scores):
    return dict(loss=float(log_loss(y, scores, labels=[0, 1])),
                accuracy=float(accuracy_score(y, scores >= 0.5)),
                ap=float(average_precision_score(y, scores)))


def partitions(train, validation, context):
    if context == "full_train":
        fitting, held = train, validation
    else:
        in_fold = train.fold_id.eq(int(context))
        fitting, held = train.loc[~in_fold], train.loc[in_fold]
    check_disjoint(fitting, held)
    return fitting, held


def run_url(train):
    from run_url_research import input_frame, make_model

    plan = ROOT / "configs/url_research_plan.json"
    ledger = pd.read_csv(RESEARCH / "fit_ledger.csv", dtype={"context": str})
    ledger = ledger.loc[ledger.stage.eq("refit") & ledger.status.eq("success")]
    audit = read_json(RESEARCH / "verification.json")
    checkpoint = ROOT / "data/interim/url_research/pretrained"
    for record in audit["pretrained"]["files"]:
        if sha256(checkpoint / record["file"]) != record["sha256"]:
            raise ValueError("Pretrained checkpoint differs: " + record["file"])
    if load_reference().sha256 != read_json(RESEARCH / "candidate_proposal.json")["reference_sha256"]:
        raise ValueError("URL research feature reference differs")
    numeric = raw_frame(train.url.tolist())[list(E2_FEATURES)]
    train = train.join(numeric)
    sources = [plan, RESEARCH/"fit_ledger.csv", RESEARCH/"partitions.csv.gz",
               RESEARCH/"verification.json", ROOT/"src/phishguard_vn/research_neural.py"]
    fold_scope = pd.read_csv(RESEARCH / "partitions.csv.gz", dtype={"context": str})
    for spec in read_json(plan)["experiments"]:
        if spec["group"] != "neural":
            continue
        name = spec["id"]
        history, runs = [], []
        cv_path = RESEARCH / f"{name}_folds.csv"
        oof_path = RESEARCH / f"{name}_oof.csv.gz"
        cv = pd.read_csv(cv_path).set_index("fold")
        oof = pd.read_csv(oof_path).set_index("id")
        for row in ledger.loc[ledger.experiment.eq(name) & ledger.context.isin(["0", "1", "2"])].itertuples():
            print(f"URL replay {name} fold {row.context}", flush=True)
            fitting, held = partitions(train, None, row.context)
            membership = fold_scope.loc[fold_scope.context.eq(row.context)].set_index("id")
            if (id_hash(fitting.id) != row.training_ids_sha256
                    or set(fitting.id) != set(membership.index[membership.role.eq("fitting")])
                    or set(held.id) != set(membership.index[membership.role.eq("held_out")])):
                raise ValueError(f"URL research fold input differs: {name}/{row.context}")
            reference = oof.loc[held.id]
            if (not reference.y_true.eq(held.target.to_numpy()).all()
                    or not reference.fold.eq(int(row.context)).all()):
                raise ValueError("Archived OOF labels or folds differ")
            params = json.loads(row.parameters)
            model = make_model(spec, params, checkpoint)
            X_fit, X_held = input_frame(fitting), input_frame(held)
            model.fit(X_fit, fitting.target, diagnostic_validation=(X_held, held.target))
            observed = model.predict_proba(X_held)[:, 1]
            elapsed = sum(epoch["train_seconds"] for epoch in model.diagnostic_history_)
            historical = json.loads(row.loss_history)
            weight_count = sum(p.numel() for p in model.model_.parameters())
            trainable_count = sum(p.numel() for p in model.model_.parameters() if p.requires_grad)
            embedding = {"char_cnn": "embedding", "fasttext_style": "embedding"}.get(name)
            module = getattr(model.model_, embedding) if embedding else None
            for epoch, original_loss in zip(model.diagnostic_history_, historical, strict=True):
                history.append(dict(model=name, context=row.context, validation_scope="train_group_cv",
                                    historical_optimizer_loss=original_loss, **epoch))
            runs.append(dict(
                model=name, context=row.context, train_support=len(fitting), validation_support=len(held),
                train_phishing=int(fitting.target.sum()), validation_phishing=int(held.target.sum()),
                training_ids_sha256=id_hash(fitting.id), validation_ids_sha256=id_hash(held.id),
                end_score_max_abs_delta=float(np.max(np.abs(observed - reference.score.to_numpy()))),
                end_decision_differences=int(np.count_nonzero((observed >= 0.5) != reference.prediction)),
                end_ap_historical=float(cv.loc[int(row.context), "ap"]),
                optimizer_loss_max_abs_delta=float(np.max(np.abs(np.array(model.loss_history_) - historical))),
                train_seconds=elapsed, historical_fit_seconds=row.fit_seconds,
                input_width=model.encoded_width_, total_parameters=weight_count,
                trainable_parameters=trainable_count, frozen_parameters=weight_count - trainable_count,
                embedding_rows=module.num_embeddings if module is not None else (
                    model.model_.encoder.config.vocab_size if name == "pretrained_url_transformer" else None),
                fitting_vocab_terms=len(model.vocabulary_) if hasattr(model, "vocabulary_") else None,
                historical_pipeline_bytes=int(cv.loc[int(row.context), "model_bytes"]),
                parameter_tensors_json=json.dumps({k: list(v.shape) for k, v in model.model_.named_parameters()}),
                optimizer="AdamW", learning_rate=model.learning_rate, weight_decay=0.01,
                batch_size=64 if name == "pretrained_url_transformer" else 256,
                epochs=model.epochs, seed=42, monitoring_threshold=0.5,
            ))
        if len(runs) != 3:
            raise ValueError(f"Missing historical outer refit for {name}")
        save(name, history, runs, sources + [cv_path, oof_path],
             VERSIONS + ["torch", "transformers", "tokenizers"])


class ObservedMLP(MLPClassifier):
    """Observe the sklearn 1.9.1 epoch hook after its original stopping check."""

    def _update_no_improvement_count(self, early_stopping, X, y, sample_weight):
        super()._update_no_improvement_count(early_stopping, X, y, sample_weight)
        self.observe_epoch(self)


def make_observed_mlp(fitting, held, features, params):
    scaler = StandardScaler()
    X_fit = scaler.fit_transform(fitting[features])
    X_held = scaler.transform(held[features])
    y_fit, y_held = fitting.target.to_numpy(), held.target.to_numpy()
    estimator = ObservedMLP(alpha=0.001, max_iter=1000, batch_size=256,
                            early_stopping=False, n_iter_no_change=20, random_state=42,
                            hidden_layer_sizes=tuple(params["model__hidden_layer_sizes"]))
    history = []
    started = time.perf_counter()

    def observe_epoch(model):
        nonlocal started
        train_seconds = time.perf_counter() - started
        fit_metrics = classification_metrics(y_fit, model.predict_proba(X_fit)[:, 1])
        held_metrics = classification_metrics(y_held, model.predict_proba(X_held)[:, 1])
        history.append(dict(
            epoch=model.n_iter_, optimizer_loss=model.loss_,
            learning_rate=float(model._optimizer.learning_rate_init), train_seconds=train_seconds,
            **{"train_" + key: value for key, value in fit_metrics.items()},
            **{"validation_" + key: value for key, value in held_metrics.items()},
        ))
        started = time.perf_counter()

    estimator.observe_epoch = observe_epoch
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always", ConvergenceWarning)
        estimator.fit(X_fit, y_fit)
    del estimator.observe_epoch
    return estimator, estimator.predict_proba(X_held)[:, 1], history, [str(w.message) for w in caught]


def prepare_v0_matrix():
    """Recreate legacy E2 with the committed v0 extractor in a separate process."""
    destination = ROOT / "data/interim/ml_evidence/e2_v0_trainval.csv"
    destination.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as staging:
        archived = subprocess.check_output(
            ["git", "archive", V0_REVISION, "src/phishguard_vn"], cwd=ROOT)
        subprocess.run(["tar", "-xf", "-", "-C", staging], input=archived,
                       env={**os.environ, "LC_ALL": "C"}, check=True)
        src = Path(staging) / "src"
        reference = src / "phishguard_vn/resources/brand_reference_v1.csv"
        if sha256(reference) != read_json(TABLES/"06_ablation_metadata.json")["reference_lf_sha256"]:
            raise ValueError("Historical v0 reference differs")
        subprocess.run([sys.executable, "-c", """
import pandas as pd
import sys
from phishguard_vn.brand_features import E2_FEATURES, build_e2_feature_table
from phishguard_vn.data import CORE_TIERS
splits = pd.concat([pd.read_csv(path, dtype=str) for path in sys.argv[2:]], ignore_index=True)
features = build_e2_feature_table(splits.loc[splits.tier.isin(CORE_TIERS), ["id", "url"]])
features.loc[features.is_valid, ["id", *E2_FEATURES]].to_csv(sys.argv[1], index=False, lineterminator=chr(10))
""", str(destination), str(SPLITS/"url_train.csv"), str(SPLITS/"url_val.csv")],
            cwd=staging, env={**os.environ, "PYTHONPATH": str(src)}, check=True)
    return destination


def run_mlp(train, validation, v0_matrix):
    """Replay shared E1 settings once and both historical E2 feature versions."""
    e1 = list(CANDIDATE_FEATURES)
    combined = pd.concat([train, validation], ignore_index=True)
    e2 = list(E2_FEATURES)
    numeric = raw_frame(combined.url.tolist())[e2]
    latest = combined.join(numeric)
    v0 = pd.read_csv(v0_matrix)
    if list(v0.columns) != ["id", *e2] or set(v0.id) != set(latest.id):
        raise ValueError("Historical v0 matrix does not match the Train + Validation IDs")
    historical = combined.merge(v0, validate="one_to_one", on="id")
    # Original ablation checked numeric E1 columns between both inputs.
    np.testing.assert_allclose(historical[e1], latest[e1], rtol=0, atol=1e-9)
    jobs = [
        ("mlp_e1", e1, historical, TABLES/"06_parameters.csv", "candidate", "E1__mlp",
         TABLES/"06_oof_predictions.csv.gz", TABLES/"06_validation_predictions.csv.gz"),
        ("mlp_e2_v0", e2, historical, TABLES/"06_parameters.csv", "candidate", "E2__mlp",
         TABLES/"06_oof_predictions.csv.gz", TABLES/"06_validation_predictions.csv.gz"),
        ("mlp_e2_v1", e2, latest, TABLES/"week6/parameters.csv", "model", "mlp",
         TABLES/"week6/oof_predictions.csv.gz", TABLES/"week6/validation_predictions.csv.gz"),
    ]
    for name, features, ready, path, key, recorded, cv_path, val_path in jobs:
        recorded_params = pd.read_csv(path, dtype={"context": str})
        choices = recorded_params.loc[recorded_params[key].eq(recorded)]
        reference = {}
        for kind, pred_path in [("train_group_cv", cv_path), ("official_validation", val_path)]:
            predictions = pd.read_csv(pred_path)
            reference[kind] = predictions.loc[predictions[key].eq(recorded)].set_index("id")
        history, runs = [], []
        for row in choices.itertuples():
            print(f"MLP replay {name} {row.context}", flush=True)
            fitting, held = partitions(ready.loc[ready.split.eq("train")],
                                       ready.loc[ready.split.eq("val")], row.context)
            params = json.loads(row.parameters)
            scope = "official_validation" if row.context == "full_train" else "train_group_cv"
            ref = reference[scope].loc[held.id]
            true_column = "true_label" if "true_label" in ref else "y_true"
            if not ref[true_column].eq(held.target.to_numpy()).all():
                raise ValueError("Archived MLP labels differ")
            model, observed, progress, fit_warnings = make_observed_mlp(fitting, held, features, params)
            count = sum(w.size for w in (*model.coefs_, *model.intercepts_))
            history.extend(dict(model=name, context=row.context, validation_scope=scope, **item)
                           for item in progress)
            runs.append(dict(
                model=name, context=row.context, validation_scope=scope, train_support=len(fitting),
                validation_support=len(held), train_phishing=int(fitting.target.sum()),
                validation_phishing=int(held.target.sum()), training_ids_sha256=id_hash(fitting.id),
                validation_ids_sha256=id_hash(held.id), warnings=fit_warnings,
                end_score_max_abs_delta=float(np.max(np.abs(observed - ref.score))),
                end_ap_historical=float(average_precision_score(held.target, ref.score)),
                train_seconds=sum(epoch["train_seconds"] for epoch in progress),
                input_width=len(features), total_parameters=int(count), trainable_parameters=int(count),
                frozen_parameters=0, architecture=[len(features), *params["model__hidden_layer_sizes"], 1],
                solver=model.solver, regularization_L2_alpha=model.alpha, activation=model.activation,
                batch_size=model.batch_size, epochs_completed=model.n_iter_, epochs_budget=model.max_iter,
                seed=model.random_state, monitoring_threshold=0.5,
                stop_rule="training objective patience, tol=1e-4, n_iter_no_change=20",
            ))
        if len(runs) != 4:
            raise ValueError(f"Missing historical MLP refits for {name}")
        sources = [path, cv_path, val_path, SPLITS/"url_val.csv"]
        if name != "mlp_e2_v1":
            sources.append(v0_matrix)
        save(name, history, runs, sources, VERSIONS)


def save(name, history, runs, sources, libraries):
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / f"{name}.csv"
    pd.DataFrame(history).to_csv(path, index=False, lineterminator="\n")
    sources += [SPLITS/"url_train.csv", TABLES/"stacking/train_ids.csv.gz", Path(__file__)]
    write_json(path.with_suffix(".json"), dict(
        scope="diagnostic_replay", evaluation_threshold=0.5,
        loss="Unweighted hard-label binary cross entropy in inference mode after each epoch. "
             "optimizer_loss is the separate mean objective accumulated during fitting.",
        train_seconds_scope="Monotonic training-only epoch time, excluding feature fitting and evaluation",
        sources={str(source.relative_to(ROOT)): sha256(source) for source in sources},
        metrics_sha256=sha256(path), environment=environment(libraries), runs=runs,
    ))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("family", choices=["url", "numeric-mlp"])
    args = parser.parse_args()
    train = frozen_train()
    with threadpool_limits(limits=2 if args.family == "url" else 1):
        if args.family == "url":
            run_url(train)
        else:
            run_mlp(train, core_split("val"), prepare_v0_matrix())


if __name__ == "__main__":
    main()
