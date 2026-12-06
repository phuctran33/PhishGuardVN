"""Render reproducible figures and descriptive tables from the saved ML evidence."""
import argparse

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
from matplotlib.patches import FancyBboxPatch
from matplotlib.ticker import MaxNLocator, PercentFormatter
import numpy as np
import pandas as pd

from ml_evidence_data import FIGURES, TABLES, core_split, read_json, read_split, sha256, write_json


CURVES = TABLES/"learning_curves"
TEST = TABLES/"official_test"
NAMES = {
    "char_cnn": "Char-CNN", "fasttext_style": "FastText-style",
    "ft_transformer": "FT-Transformer", "pretrained_url_transformer": "BERT-tiny",
    "mlp_e1": "MLP E1", "mlp_e2_v0": "MLP E2 v0", "mlp_e2_v1": "MLP E2 v1",
    "student_mlp_kd": "Student MLP · Core + Bronze KD", "student_mlp_core_kd": "Student MLP · Core KD",
    "student_mlp_hard": "Student MLP · hard labels", "student_byte_cnn_small": "Student byte CNN · small",
    "student_byte_cnn_large": "Student byte CNN · large",
    "student_mlp_kd_release_vocab": "Student MLP · frozen release vocabulary",
    "teacher_v2": "Teacher v2", "student_int8": "Student int8", "teacher_v1": "Teacher v1",
    "catboost_e2": "CatBoost E2", "lr_balanced_e1": "Balanced LR E1", "dummy_e1": "Dummy E1",
}
COLORS = ["#1b6ba6", "#c04f16", "#26724d", "#7c4e96", "#a0365d", "#64748b"]
plt.rcParams.update({"font.size": 10, "axes.spines.top": False, "axes.spines.right": False,
                     "axes.labelcolor": "#17293c", "text.color": "#17293c", "svg.fonttype": "none",
                     "svg.hashsalt": "phishguard-ml-evidence"})


def save_figure(fig, folder, name, title, caption, top=.93):
    folder.mkdir(parents=True, exist_ok=True)
    fig.suptitle(title, fontsize=14, fontweight="bold", x=.06, ha="left")
    fig.text(.06, .015, caption, color="#43536b", fontsize=8.5, ha="left")
    fig.tight_layout(rect=(0, .055, 1, top))
    output = folder/f"{name}.svg"
    fig.savefig(output, facecolor="white", metadata={"Date": None})
    svg = output.read_text(encoding="utf-8")
    output.write_text("\n".join(line.rstrip() for line in svg.splitlines()) + "\n", encoding="utf-8")
    plt.close(fig)


def learning_figures():
    folder = FIGURES/"learning_curves"
    diagnostics = []
    frames = []
    for model in ["mlp_e1", "mlp_e2_v0", "mlp_e2_v1", "char_cnn", "fasttext_style",
                  "ft_transformer", "pretrained_url_transformer", "student"]:
        source = CURVES/f"{model}.csv"
        if sha256(source) != read_json(source.with_suffix(".json"))["metrics_sha256"]:
            raise ValueError(f"Learning curve changed: {source}")
        frames.append(pd.read_csv(source, dtype={"context": str}))
    all_metrics = pd.concat(frames, ignore_index=True)
    for model, model_rows in all_metrics.groupby("model", sort=False):
        student = model.startswith("student")
        index = "step" if student else "epoch"
        has_kd_objective = student and model != "student_mlp_hard"
        columns = [("loss", "Hard-label BCE (nats / URL)"), ("accuracy", "Accuracy"),
                   ("ap", "Average precision")]
        if has_kd_objective:
            columns.append(("training_objective_loss", "Weighted train KD BCE (nats / URL)"))
        fig, axes = plt.subplots(1, len(columns), figsize=(3.48*len(columns), 3.8))
        fold_keys = []
        for j, (context, rows) in enumerate(model_rows.groupby("context")):
            rows = rows.sort_values(index)
            if not rows[index].is_monotonic_increasing or rows[index].duplicated().any():
                raise ValueError(f"Invalid observations for {model}/{context}")
            label = f"Fold {context}" if context != "full_train" else "Full Train / Official Validation"
            shade = COLORS[j]
            fold_keys.append(Line2D([0], [0], color=shade, label=label, lw=2))
            for ax, (col, title) in zip(axes, columns, strict=True):
                if col == "training_objective_loss":
                    ax.plot(rows[index], rows[col], color=shade, lw=1.4)
                else:
                    ax.plot(rows[index], rows["train_"+col], color=shade, lw=1.4)
                    ax.plot(rows[index], rows["validation_"+col], color=shade, lw=1.4, ls="--")
                if col in {"ap", "accuracy"}:
                    ax.yaxis.set_major_formatter(PercentFormatter(1))
                ax.set_title(title, fontsize=9, loc="left")
                ax.set_xlabel("Optimizer step" if student else "Epoch")
                ax.xaxis.set_major_locator(MaxNLocator(integer=True, nbins=5))
                ax.grid(axis="y", alpha=.2)
            first, end = rows.iloc[0], rows.iloc[-1]
            best_loss = rows.loc[rows.validation_loss.idxmin()]
            diagnostics.append(dict(
                model=model, context=context, validation_scope=end.validation_scope,
                observation=index, first=int(first[index]), terminal=int(end[index]),
                train_loss_first=first.train_loss, train_loss_final=end.train_loss,
                validation_loss_first=first.validation_loss, validation_loss_final=end.validation_loss,
                min_validation_loss=best_loss.validation_loss, min_validation_loss_iteration=int(best_loss[index]),
                validation_loss_increase_after_minimum=end.validation_loss-best_loss.validation_loss,
                validation_loss_increased_observations=int(rows.validation_loss.diff().gt(0).sum()),
                train_loss_change=end.train_loss-first.train_loss, val_minus_train_bce=end.validation_loss-end.train_loss,
                train_accuracy_final=end.train_accuracy, validation_accuracy_final=end.validation_accuracy,
                train_ap_final=end.train_ap, validation_ap_final=end.validation_ap,
                train_minus_val_accuracy=end.train_accuracy-end.validation_accuracy,
                train_minus_val_ap=end.train_ap-end.validation_ap,
            ))
        fold_keys.extend([Line2D([0], [0], color="#27384b", label="Train"),
                          Line2D([0], [0], color="#27384b", ls="--", label="Validation")])
        fig.legend(handles=fold_keys, loc="upper right", bbox_to_anchor=(.98, .94),
                   ncol=3, frameon=False, fontsize=8, handlelength=1.8, columnspacing=1.1)
        csv_name = "student.csv" if student else f"{model}.csv"
        save_figure(fig, folder, model, NAMES[model],
                    f"Source  reports/tables/learning_curves/{csv_name}   ·   Diagnostic replay   ·   "
                    "Solid lines show Train, dashed lines show validation.", top=.84)
    summary = pd.DataFrame(diagnostics)
    summary.to_csv(CURVES/"gap_by_run.csv", index=False, lineterminator="\n")
    fold_summary = (summary.loc[summary.validation_scope.eq("train_group_cv")]
                    .groupby("model")[["validation_ap_final", "validation_accuracy_final",
                                       "train_minus_val_ap", "train_minus_val_accuracy"]]
                    .agg(["mean", "std", "min", "max"]))
    fold_summary.columns = ["_".join(column) for column in fold_summary.columns]
    fold_summary.to_csv(CURVES/"group_cv_spread.csv", lineterminator="\n")
    gap = summary.loc[summary.validation_scope.eq("train_group_cv")]
    fig, axes = plt.subplots(1, 2, figsize=(10, 5.5), sharey=True)
    models = gap.model.unique()
    for ax, metric in zip(axes, ["train_minus_val_accuracy", "train_minus_val_ap"], strict=True):
        for i, model in enumerate(models):
            scores = gap.loc[gap.model.eq(model), metric]
            ax.plot([scores.min(), scores.max()], [i, i], color="#b9cae4", lw=3)
            ax.scatter(scores, np.full(len(scores), i), color=COLORS[0], s=17, zorder=3)
        ax.set_xlabel(("Accuracy" if "accuracy" in metric else "Average precision") + " gap (percentage points)")
        ax.xaxis.set_major_formatter(PercentFormatter(1, symbol=""))
        ax.axvline(0, color="#52667a", lw=.8, ls=":")
        ax.grid(axis="x", alpha=.2)
    axes[0].set_yticks(range(len(models)), [NAMES[name] for name in models])
    save_figure(fig, folder, "terminal_cv_gaps", "Train–validation gaps at the final observation",
                "Source  reports/tables/learning_curves/gap_by_run.csv   ·   Points are development folds.")


def test_figures(metrics, scored):
    folder = FIGURES/"official_test"
    metrics = metrics.loc[metrics.scope.eq("official_test_core")].set_index("model")
    names = list(metrics.index)
    palette = dict(zip(names, COLORS, strict=True))
    core_count = int(metrics.iloc[0].eligible_rows)
    positives = int(metrics.iloc[0].eligible_phishing)
    fig, axes = plt.subplots(2, 3, figsize=(10.3, 6.7))
    for ax, (name, item) in zip(axes.flat, metrics.iterrows(), strict=True):
        matrix = [[item.tn, item.fp], [item.fn, item.tp]]
        ax.imshow(matrix, cmap="Blues", vmin=0, vmax=4000)
        for (i, j), value in np.ndenumerate(matrix):
            ax.text(j, i, f"{int(value):,}", ha="center", va="center", fontsize=13,
                    color="white" if value > 2100 else "#173250")
        ax.set_title(NAMES[name], fontsize=11, loc="left")
        ax.set_xticks([0, 1], ["Benign", "Phishing"])
        ax.set_yticks([0, 1], ["Benign", "Phishing"])
        ax.set_xlabel("Predicted label")
        ax.set_ylabel("True label")
        ax.spines[["left", "bottom"]].set_visible(False)
    save_figure(fig, folder, "confusion_matrices", "Official Test confusion matrices",
                f"Source  reports/tables/official_test/metrics.csv   ·   {core_count:,} URLs per model   ·   Cells show URL counts.")
    for curve, x, y, title, stat in [
        ("pr", "recall", "precision", "Precision–recall curves", "average_precision"),
        ("roc", "fpr", "tpr", "ROC curves", "roc_auc"),
    ]:
        data = pd.read_csv(TEST/f"{curve}_points.csv.gz")
        data = data.loc[data.scope.eq("official_test_core")]
        fig, ax = plt.subplots(figsize=(7.45, 5.6))
        for name in names:
            group = data.loc[data.model.eq(name)]
            label = f"{NAMES[name]}  ({'AP' if curve == 'pr' else 'AUC'} {metrics.loc[name, stat]:.3f})"
            if curve == "pr":
                ax.step(group[x], group[y], where="post", label=label, color=palette[name])
            else:
                ax.plot(group[x], group[y], label=label, color=palette[name])
        if curve == "pr":
            ax.axhline(positives/core_count, ls=":", color="#627183", lw=1, label="Positive prevalence")
        else:
            ax.plot([0, 1], [0, 1], ls=":", color="#627183", lw=1, label="Chance line")
        ax.set(xlim=(0, 1), ylim=(0, 1.025), xlabel="Recall" if curve == "pr" else "False-positive rate",
               ylabel="Precision" if curve == "pr" else "True-positive rate")
        ax.xaxis.set_major_formatter(PercentFormatter(1))
        ax.yaxis.set_major_formatter(PercentFormatter(1))
        ax.legend(loc="lower left" if curve == "pr" else "lower right", fontsize=8, framealpha=.94)
        ax.grid(alpha=.2)
        save_figure(fig, folder, curve, f"Official Test · {title}",
                    f"Source  reports/tables/official_test/{curve}_points.csv.gz   ·   {core_count:,} scored URLs."
                    + (" AP is computed from recall increments." if curve == "pr" else ""))
    fig, axes = plt.subplots(2, 3, figsize=(10.7, 6.3))
    for ax, name in zip(axes.flat, names, strict=True):
        rows = scored.loc[scored.model.eq(name)]
        lo, hi = float(rows.score.min()), float(rows.score.max())
        bins = np.linspace(lo, hi, 23) if lo < hi else np.linspace(lo-.05, hi+.05, 11)
        for cls, color in zip([0, 1], COLORS[:2], strict=True):
            scores = rows.loc[rows.y_true.eq(cls), "score"]
            ax.hist(scores, bins=bins, weights=np.full(len(scores), 1/len(scores)),
                    label=["Benign", "Phishing"][cls], histtype="step", color=color, lw=1.35)
        ax.axvline(metrics.loc[name, "threshold"], color="#49576a", ls="--", lw=.9, label="Frozen cutoff")
        ax.set_title(NAMES[name], fontsize=10, loc="left")
        ax.set_xlabel("SVM margin" if name == "teacher_v1" else "Model score")
        ax.set_ylabel("Share within class")
        ax.yaxis.set_major_formatter(PercentFormatter(1))
    handles, labels = axes.flat[0].get_legend_handles_labels()
    fig.legend(handles, labels, loc="upper right", bbox_to_anchor=(.98, .982), ncol=3, frameon=False,
               fontsize=8)
    save_figure(fig, folder, "score_distribution", "Official Test score distributions",
                "Source  reports/tables/official_test/predictions.csv.gz   ·   Score scale varies by model.")


def official_test_analysis():
    predictions = pd.read_csv(TEST/"predictions.csv.gz")
    cohort = pd.read_csv(TEST/"cohort.csv.gz")
    scored = predictions.dropna(subset=["prediction"]).merge(
        cohort, on="id", validate="many_to_one", suffixes=("", "_audit"))
    scored["error"] = np.select([scored.y_true.eq(0) & scored.prediction.eq(1),
                                scored.y_true.eq(1) & scored.prediction.eq(0)],
                               ["FP", "FN"], default="correct")
    class_slice = []
    for dimension in ["source", "tier", "url_type", "url_format", "reference_signal"]:
        for (model, stratum), g in scored.groupby(["model", dimension], dropna=False):
            n0 = int(g.y_true.eq(0).sum())
            n1 = len(g)-n0
            fp, fn = (int(g.error.eq(value).sum()) for value in ("FP", "FN"))
            class_slice.append(dict(model=model, dimension=dimension, stratum=stratum, rows=len(g),
                                    benign=n0, phishing=n1, fp=fp, fn=fn,
                                    fpr=fp/n0 if n0 else None, fnr=fn/n1 if n1 else None))
    pd.DataFrame(class_slice).to_csv(TEST/"error_strata.csv", index=False, lineterminator="\n")
    distribution = (scored.groupby(["model", "y_true", "error"]).score.describe(percentiles=[.05, .5, .95])
                    .reset_index().rename(columns={"count": "rows", "5%": "p05", "50%": "p50", "95%": "p95"}))
    distribution.to_csv(TEST/"score_quantiles.csv", index=False, lineterminator="\n")
    errors = scored.loc[scored.error.isin(["FP", "FN"])].copy()
    errors["distance_from_threshold"] = (errors.score-errors.threshold).abs()
    examples = (errors.sort_values(["distance_from_threshold", "id"], ascending=[False, True])
                .groupby(["model", "error", "reference_signal"], dropna=False).head(3).copy())
    examples["analysis_prompt"] = np.select(
        [examples.error.eq("FP") & examples.reference_signal, examples.error.eq("FN") & examples.reference_signal,
         examples.error.eq("FP")],
        ["Check benign brand context and structural cues.",
         "Check whether the reference cue is shared with benign examples.",
         "Compare URL structure with positive examples within the same source."],
        default="Check whether URL-only representation omits relevant context.")
    examples[["model", "error", "id", "y_true", "prediction", "score", "threshold", "source",
              "tier", "host_defanged", "url_type", "url_format", "reference_signal", "brand_in_domain",
              "brand_in_subdomain", "brand_in_path", "brand_domain_mismatch", "brand_typo_score",
              "homoglyph_brand_hit", "idna_flag", "susp_token_cnt", "analysis_prompt"]].to_csv(
        TEST/"error_examples.csv", index=False, lineterminator="\n")
    test_figures(pd.read_csv(TEST/"metrics.csv"), scored)


def split_tables():
    prevalence, population = [], []
    for partition in ["train", "val", "test"]:
        raw = read_split(partition)
        core = core_split(partition)
        for population_name, rows in [("raw", raw), ("gold_silver", raw.loc[raw.tier.isin(["gold", "silver"])]),
                                      ("eligible_core", core)]:
            population.append(dict(split=partition, population=population_name, urls=len(rows),
                                   benign=int(rows.label.eq("benign").sum()),
                                   phishing=int(rows.label.eq("phishing").sum())))
        core["format"] = np.where(core.url.str.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*://"),
                                  "explicit_scheme", "implicit_scheme")
        for (source, fmt), rows in core.groupby(["source", "format"]):
            count = int(rows.target.sum())
            prevalence.append(dict(split=partition, source=source, url_format=fmt,
                                   rows=len(rows), registrable_domains=rows.registrable_domain.nunique(),
                                   phishing=count, benign=len(rows)-count, prevalence=count/len(rows)))
    path = TABLES/"ml_evidence"
    path.mkdir(parents=True, exist_ok=True)
    population = pd.DataFrame(population)
    population["share_within_population"] = population.urls/population.groupby("population").urls.transform("sum")
    population["phishing_prevalence"] = population.phishing/population.urls
    population.to_csv(path/"split_populations.csv", index=False, lineterminator="\n")
    pd.DataFrame(prevalence).to_csv(path/"source_format_label.csv", index=False, lineterminator="\n")


def architecture_diagrams():
    diagrams = [
        ("MLP E1 / E2", ["12 E1 or 20 E2\nnumeric features", "Fitted\nStandardScaler",
                         "Dense 32 + ReLU\nOptional dense 16 + ReLU", "Dense 1 +\nsigmoid"]),
        ("Char-CNN", ["256 character IDs\nfit vocabulary + pad/UNK", "Embedding\n32 per character",
                      "Conv1D × 3 · ReLU\nk 3, 5, 7 · 32 filters each", "Max pool + concat\n96 → 1 → sigmoid"]),
        ("FastText-style", ["Up to 512 terms\ntokens and hashed n-grams", "EmbeddingBag\n32-wide mean",
                           "Dense\n32 → 1", "Sigmoid"]),
        ("FT-Transformer", ["20 scaled E2 features", "Learned 32-D tokens\nplus CLS",
                           "Encoder × 1 · 2 heads\nFFN 64 · GELU · p=.10", "CLS · LayerNorm\n32 → 1 → sigmoid"]),
        ("BERT-tiny", ["64 WordPiece IDs\n+ attention mask", "Embeddings\n128 dimensions",
                       "BERT blocks × 2\n2 heads · FFN 512", "CLS token\n128 → 1 → sigmoid"]),
        ("Student MLP", ["Canonical char TF-IDF\n4,096 fitted terms", "Dense 4,096 → 64\nint8 first weight",
                         "ReLU · dense 64 → 1", "Sigmoid"]),
        ("Student byte CNN", ["128 UTF-8 byte IDs\npadding ID 0", "Embedding 6 / 8",
                              "Conv1D k=5 · ReLU\n16 / 24 filters", "Global max pool\nDense 1 · sigmoid"]),
    ]
    fig, ax = plt.subplots(figsize=(11, 8.1))
    ax.set(xlim=(0, 10), ylim=(0, len(diagrams)))
    ax.axis("off")
    for i, (name, stages) in enumerate(diagrams):
        y = len(diagrams)-i-1
        ax.text(.05, y+.84, name, fontsize=11, fontweight="bold")
        for j, stage in enumerate(stages):
            x = .06+2.51*j
            ax.add_patch(FancyBboxPatch((x, y+.1), 2.27, .54, boxstyle="round,pad=0.02,rounding_size=.045",
                                       fc="#e8f0f8" if j != 3 else "#e9f2eb", ec="#95acc4", lw=.8))
            ax.text(x+1.135, y+.37, stage, ha="center", va="center", fontsize=9)
            if j:
                ax.annotate("", (x-.035, y+.37), (x-.2, y+.37),
                            arrowprops=dict(arrowstyle="->", lw=.8, color="#365c80"))
    save_figure(fig, FIGURES/"ml_evidence", "architectures", "Neural architectures used in PhishGuardVN",
                "Sources  reports/tables/ml_evidence/architecture.csv and the training implementations. "
                "Binary outputs are single logits followed by sigmoid.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=["official-test", "learning-curves", "all"])
    args = parser.parse_args()
    if args.stage in ["official-test", "all"]:
        official_test_analysis()
        split_tables()
    if args.stage in ["learning-curves", "all"]:
        learning_figures()
        architecture_diagrams()
    artifacts = [*FIGURES.glob("learning_curves/*.svg"), *FIGURES.glob("official_test/*.svg"),
                 *FIGURES.glob("ml_evidence/*.svg")]
    write_json(TABLES/"ml_evidence/figure_sha256.json", {
        str(path.relative_to(FIGURES)): sha256(path) for path in sorted(artifacts)})


if __name__ == "__main__":
    main()
