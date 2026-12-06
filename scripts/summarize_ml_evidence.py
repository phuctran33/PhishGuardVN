"""Collect verified model and training specifications and compare frozen Train/Test metrics."""
import argparse
import ast
from pathlib import Path
import tomllib

import joblib
import numpy as np
import pandas as pd
from sklearn.pipeline import Pipeline
from threadpoolctl import threadpool_limits

from evaluate_official_test import OUT as TEST, measure, verified_freeze
from ml_evidence_data import ROOT, TABLES, frozen_train, read_json, sha256, write_json
from phishguard_vn.released_teacher import load_released_teacher
from phishguard_vn.stacking import raw_frame
from phishguard_vn.teacher import load_teacher
from prepare_android_mlp import ARTIFACT, MANIFEST_FILE, load_student


OUT = TABLES/"ml_evidence"
CURVES = TABLES/"learning_curves"
ARCHITECTURES = {
    "char_cnn": ("character IDs", "embedding, 3 parallel Conv1d, max pool and dense",
                 "32 conv filters each, dense input 96", 32, "3/5/7", None, "ReLU and sigmoid", 0),
    "fasttext_style": ("regex token and hashed subword IDs",
                      "EmbeddingBag (mean), dense", "dense input 32", 32, None, None, "sigmoid", 0),
    "ft_transformer": ("scaled E2 vector",
                       "feature embeddings + CLS, one attention block, output LayerNorm and dense",
                       "FFN 64, token width 32", 32, None, 2, "GELU and sigmoid", 0.1),
    "pretrained_url_transformer": ("WordPiece token IDs and attention mask", "embedding, two BERT blocks, CLS dense",
                                   "FFN 512, hidden width 128", 128, None, 2, "GELU and sigmoid", 0.1),
    "sparse_mlp": ("canonical character TF-IDF",
                   "dense ReLU, dense sigmoid", 64, None, None, None, "ReLU and sigmoid", 0),
    "byte_cnn": ("UTF-8 byte IDs", "embedding, Conv1d, masked global max pool, dense",
                 "16 or 24 filters", "6 or 8", "5", None, "ReLU and sigmoid", 0),
}


def params(model):
    if isinstance(model, Pipeline):
        return {name: params(step) for name, step in model.steps}
    values = {}
    for key, value in model.get_params(deep=False).items():
        if isinstance(value, type):
            value = f"{value.__module__}.{value.__name__}"
        elif isinstance(value, float) and np.isnan(value):
            value = None  # XGBoost uses NaN for unset defaults.
        values[key] = value
    return dict(estimator=type(model).__name__, parameters=values)


def notebook_config(name):
    path = ROOT/"notebooks"/f"{name}.ipynb"
    source = ["".join(cell["source"]) for cell in read_json(path)["cells"] if cell["cell_type"] == "code"]
    imports = [node for node in ast.parse(source[0]).body if isinstance(node, (ast.Import, ast.ImportFrom))]
    namespace = {"SEED": 42}
    exec(compile(ast.Module(body=imports, type_ignores=[]), str(path), "exec"), namespace)
    # The definition cell is the historical source of estimator defaults and grids.
    exec(compile(source[2], str(path), "exec"), namespace)
    return ({name: params(estimator) for name, estimator in namespace["models"].items()},
            namespace["param_grids"], str(path.relative_to(ROOT)), sha256(path))


def collect_specs(research):
    baseline = tomllib.loads((ROOT/"configs/baseline.toml").read_text())
    nested = tomllib.loads((ROOT/"configs/archive/e2_models_nested_v1.toml").read_text())
    url_plan = read_json(ROOT/"configs/url_research_plan.json")
    stacking = read_json(ROOT/"configs/teacher_v2_plan.json")
    archive = read_json(research/"reports/tables/student_bronze_kd/research_manifest.json")
    specs = {"baseline_w4": baseline, "historical_nested_w5": nested}
    for key, nb, param_file, meta_file, timing in [
        ("readable_e1", "05_advanced_models", "05_readable_parameters.csv", "05_readable_metadata.json",
         "05_resource_benchmark.csv"),
        ("e1_e2_v0", "05_e2_ablation", "06_parameters.csv", "06_ablation_metadata.json", "06_resources.csv"),
        ("expanded_e2_v1", "06_teacher_v1", "week6/parameters.csv", "week6/teacher_selection.json",
         "week6/resources.csv"),
    ]:
        candidates, grids, notebook, notebook_sha256 = notebook_config(nb)
        specs[key] = dict(
            source=notebook, source_sha256=notebook_sha256, seed=42,
            selection="Nested 3 outer × 2 inner Train Group CV, grid Search by mean AP.",
            estimators=candidates, search_grid=grids,
            selected_parameters=pd.read_csv(TABLES/param_file, dtype={"context": str}).to_dict("records"),
            run_provenance=f"reports/tables/{meta_file}", historical_resource_measurements=f"reports/tables/{timing}",
        )
    specs["objectives_and_solvers"] = {
        "DummyClassifier": "Most-frequent decision rule; no optimized loss.",
        "LogisticRegression": "Binary logistic loss with L2 in these recipes; L-BFGS or liblinear as configured.",
        "SVC": "RBF soft-margin SVM, libsvm SMO-type optimization; margin at zero. "
               "The archived nested E1 protocol added sigmoid calibration with fitted-side group CV.",
        "LinearSVC": "L2-penalized squared hinge with liblinear; likelihood calibration absent.",
        "MLPClassifier": "Binary log loss plus L2 penalty, Adam; training-loss patience with early_stopping=False.",
        "HistGradientBoostingClassifier": "Binary log loss, stagewise histogram gradient boosting.",
        "RandomForestClassifier": "Gini split criterion, bootstrap tree construction.",
        "ExtraTreesClassifier": "Gini split criterion, randomized candidate splits.",
        "BalancedRandomForestClassifier": "Gini split criterion, with class-balanced sampling for each tree.",
        "LGBMClassifier": "Binary log loss, histogram gradient boosting.",
        "XGBClassifier": "binary:logistic objective, tree_method=hist.",
        "CatBoostClassifier": "Logloss, gradient-boosted trees (CatBoost CPU).",
    }
    specs["url_research"] = dict(
        **url_plan, historical_fit_times_and_selected_parameters="reports/tables/url_research/fit_ledger.csv",
        training_objective="Neural models use BCEWithLogitsLoss, unweighted binary labels.",
        optimizer="AdamW, weight_decay 0.01; fixed LR and fixed epoch budgets.",
        training_order="Seed 42 for initialization and epoch-wise permutation of fitting rows.",
        scoring="No scheduler or early stopping. The pretrained BERT-tiny backbone is fine-tuned end-to-end.",
        historical_runtime="reports/tables/url_research/verification.json",
    )
    specs["stacking"] = dict(**stacking, full_fitting_and_threshold_selection="reports/tables/stacking/candidate/metadata.json",
                             historical_fit_times="reports/tables/stacking/fit_ledger.csv",
                             runtime="reports/tables/stacking/execution_manifest.json")
    specs["student"] = dict(
        source_commit=read_json(ARTIFACT/MANIFEST_FILE)["research_revision"],
        released=read_json(ARTIFACT/MANIFEST_FILE)["training"], historical_library_versions=archive["model_runtime_versions"],
        study_settings=archive["registered_settings"],
        linear_and_tree_controls="Pinned Student archive, scripts/kd_bronze_{sparse,trees}.py and screen_runs.csv",
        objective="Weighted binary cross entropy against mixed fitting Core targets and soft Bronze targets.",
        optimization="Adam beta1=.9, beta2=.999, eps=1e-8; batch shuffle cycles permutations; no scheduler, "
                     "dropout, validation-based stopping, class weights or balanced sampling.",
        hard_only_search=read_json(research/"reports/tables/student_bronze_kd/mlp_final_lock.json"),
    )
    specs["frozen_final_evaluation"] = "reports/tables/official_test/freeze.json"
    write_json(OUT/"training_config.json", specs)


def collect_architectures():
    legacy_sizes = pd.read_csv(TABLES/"06_resources.csv").groupby("candidate").serialized_pipeline_bytes.first()
    current_sizes = pd.read_csv(TABLES/"week6/comparison.csv").set_index("model").pipeline_bytes
    release = read_json(ARTIFACT/MANIFEST_FILE)
    rows = []
    for model in ["mlp_e1", "mlp_e2_v0", "mlp_e2_v1", "char_cnn", "fasttext_style",
                  "ft_transformer", "pretrained_url_transformer", "student"]:
        source = CURVES/f"{model}.json"
        for run in read_json(source)["runs"]:
            total = run["total_parameters"]
            name = run["model"]
            count = run["trainable_parameters"] if "trainable_parameters" in run else total
            size, size_scope = run.get("historical_pipeline_bytes"), "Historical outer-fit serialized pipeline"
            if model.startswith("mlp"):
                size = None
                if run["context"] == "full_train":
                    size = {"mlp_e1": legacy_sizes.get("E1__mlp"), "mlp_e2_v0": legacy_sizes.get("E2__mlp"),
                            "mlp_e2_v1": current_sizes.get("mlp")}[model]
                size_scope = "Historical full-Train serialized pipeline" if size is not None else "Unpublished"
                details = ("numeric features", f"StandardScaler and {len(run['architecture'])-1} dense layers",
                           str(run["architecture"][1:-1]), None, None, None, "ReLU and sigmoid", 0)
            elif model == "student":
                details = ARCHITECTURES[run["family"]]
                size_scope = "Raw float32 parameter arrays; excludes preprocessing and container"
                size = run["parameter_bytes"]
            else:
                details = ARCHITECTURES[name]
            representation, layers, hidden, embedding, kernels, heads, activation, dropout = details
            if name == "student_byte_cnn_small":
                hidden, embedding = 16, 6
            if name == "student_byte_cnn_large":
                hidden, embedding = 24, 8
            frozen_pad = embedding if run.get("family") == "byte_cnn" or name in {"char_cnn", "fasttext_style"} else 0
            rows.append(dict(model=name, context=run["context"], input_representation=representation,
                             input_width=run["input_width"], logit_dim=1, layers=layers, hidden_units=hidden,
                             embedding_dim=embedding, embedding_rows=run.get("embedding_rows", 257 if frozen_pad
                                                            and run.get("family") == "byte_cnn" else None),
                             kernel_sizes=kernels, attention_heads=heads, activation=activation, dropout=dropout,
                             total_parameters=total, trainable_parameters=count, frozen_parameters=total-count,
                             padding_coefficients_without_gradient=frozen_pad,
                             artifact_bytes=size, artifact_size_scope=size_scope,
                             provenance=str(source.relative_to(ROOT))))
    compact = load_student()
    count = compact.codes.size+compact.hidden_bias.size+compact.output_weight.size+1
    rows.append(dict(model=release["model_version"], context="frozen_release",
                     input_representation="canonical character TF-IDF", input_width=len(compact.indices),
                     logit_dim=1, layers="2 dense layers; int8 first weight with per-unit scale",
                     hidden_units=64, activation="ReLU and sigmoid", dropout=0, total_parameters=count,
                     trainable_parameters=count, frozen_parameters=0, padding_coefficients_without_gradient=0,
                     artifact_bytes=release["model"]["bytes"], artifact_size_scope="Released gzip model data",
                     provenance="artifacts/student_mlp_android/manifest.json"))
    old = ROOT/"models/week6_teacher_v1.joblib"
    bundle = joblib.load(old)  # tracked historical package, separate from the released text Teacher v1
    pipeline = bundle["models"][bundle["selected_model"]]
    estimator = pipeline.named_steps["model"]
    count = sum(w.size for w in (*estimator.coefs_, *estimator.intercepts_))
    rows.append(dict(model="historical_week6_mlp_checkpoint", context="frozen_historical",
                     input_representation="E2 numeric", input_width=len(bundle["feature_names"]), logit_dim=1,
                     layers=f"StandardScaler and {estimator.n_layers_-1} dense layers",
                     hidden_units=list(estimator.hidden_layer_sizes), activation="ReLU and sigmoid", dropout=0,
                     total_parameters=count, trainable_parameters=count, frozen_parameters=0,
                     artifact_bytes=old.stat().st_size, artifact_size_scope="Historical entire joblib bundle",
                     provenance=str(old.relative_to(ROOT))))
    pd.DataFrame(rows).to_csv(OUT/"architecture.csv", index=False, lineterminator="\n")


def frozen_train_vs_test():
    freeze = verified_freeze()
    train = frozen_train()
    released = load_released_teacher(ROOT)
    v1 = load_teacher(ROOT, read_json(ROOT/"configs/week6_teacher_lock.json"))
    student = load_student()
    urls = train.url.tolist()
    numeric = raw_frame(urls, released.candidate.reference)
    rows = []
    for model in freeze["models"]:
        name = model["model"]
        if name == "teacher_v2":
            y_hat = pd.DataFrame(released.predict_batch(urls))
        elif name == "teacher_v1":
            y_hat = pd.DataFrame(v1.predict_batch(urls))
        elif name == "student_int8":
            y_hat = pd.DataFrame([student.predict(url) for url in urls])
        else:
            estimator = joblib.load(ROOT/model["artifact"]["path"])
            features = numeric[model["feature_schema"]]
            y_hat = pd.DataFrame(dict(score=estimator.predict_proba(features)[:, 1],
                                      class_id=estimator.predict(features)))
        rows.append(dict(model=name, threshold=model["threshold"], scope="official_train_resubstitution",
                         **measure(train.target, y_hat.class_id, y_hat.score, train.target)))
    test = pd.read_csv(TEST/"metrics.csv")
    selected = ["model", "scope", "threshold", "scored_rows", "scored_benign", "scored_phishing", "accuracy",
                "balanced_accuracy", "precision", "recall", "f1", "specificity", "fpr", "fnr",
                "average_precision", "roc_auc", "tp", "tn", "fp", "fn"]
    pd.concat([pd.DataFrame(rows), test], ignore_index=True)[selected].to_csv(
        OUT/"frozen_train_test_comparison.csv", index=False, lineterminator="\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--research-root", type=Path, required=True)
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    collect_specs(args.research_root.resolve())
    collect_architectures()
    with threadpool_limits(limits=1):
        frozen_train_vs_test()


if __name__ == "__main__":
    main()
