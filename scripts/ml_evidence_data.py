"""Shared offline cohort reconstruction for the ML evidence scripts."""
import hashlib
import json
from importlib.metadata import version
from pathlib import Path
import os
import platform
import subprocess
import sys

import pandas as pd

from phishguard_vn.data import CORE_TIERS, LABEL_MAP
from phishguard_vn.url_parser import parse_url


ROOT = Path(__file__).resolve().parents[1]
TABLES = ROOT / "reports/tables"
FIGURES = ROOT / "reports/figures"
SPLITS = ROOT / "data/splits"


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def id_hash(ids):
    return hashlib.sha256("\n".join(ids).encode("utf-8")).hexdigest()


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path, result):
    path.write_text(json.dumps(result, indent=2, ensure_ascii=False, allow_nan=False) + "\n",
                    encoding="utf-8", newline="\n")


def environment(libraries):
    return dict(python=platform.python_version(), platform=platform.platform(),
                versions={library: version(library) for library in libraries})


def read_split(partition):
    frame = pd.read_csv(SPLITS / f"url_{partition}.csv", dtype=str, keep_default_na=False)
    if not frame["split"].eq(partition).all():
        raise ValueError(f"Unexpected split column in {partition}")
    return frame


def core_split(partition):
    frame = read_split(partition)
    frame = frame.loc[frame.tier.isin(CORE_TIERS),
                      ["id", "url", "label", "tier", "split", "channel", "source"]].copy()
    parsed = frame.url.map(parse_url)
    frame["registrable_domain"] = parsed.map(lambda row: row.registrable_domain if row.is_valid else None)
    frame = frame.dropna(subset=["registrable_domain"]).sort_values("id").reset_index(drop=True)
    frame["target"] = frame.label.map(LABEL_MAP)
    if not frame.id.is_unique or set(frame.target) != {0, 1}:
        raise ValueError(f"Invalid core IDs or labels in {partition}")
    return frame


def frozen_train():
    frame = core_split("train")
    frozen = pd.read_csv(TABLES / "stacking/train_ids.csv.gz").set_index("id")
    aligned = frozen.reindex(frame.id)
    expected = frame[["target", "registrable_domain"]].set_axis(frame.id)
    if not frozen.index.is_unique or len(frame) != len(frozen) or not expected.equals(aligned[expected.columns]):
        raise ValueError("Core Train differs from the archived stacking split")
    frame["fold_id"] = aligned.fold_id.to_numpy()
    return frame


def check_disjoint(fitting, held):
    for key in ("id", "url", "registrable_domain"):
        if set(fitting[key]) & set(held[key]):
            raise ValueError(f"Fitting and holdout overlap by {key}")
    if set(fitting.target) != {0, 1} or set(held.target) != {0, 1}:
        raise ValueError("Both fitting and holdout require two classes")


def student_bronze_ids(research):
    """Invoke the original sampling code from the pinned research revision."""
    from prepare_android_mlp import ARTIFACT, MANIFEST_FILE, REFERENCE_REV, verified_research

    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=research, text=True).strip()
    if revision != REFERENCE_REV:
        raise ValueError("Student diagnostic requires the pinned research revision")
    verified_research(research)
    output = subprocess.check_output([sys.executable, "-c", """
import json
from kd_bronze_data import bronze_pool, core_train
from train_lightgbm_student import verify_cv_targets
train = core_train()
verify_cv_targets(train)
pool, _ = bronze_pool(train)
print(json.dumps({"core": train.id.tolist(), "pool": pool.id.tolist()}))
"""], cwd=research / "scripts", text=True,
        env={**os.environ, "PYTHONPATH": str(research / "src")})
    cohort = json.loads(output)
    frozen = read_json(ARTIFACT/MANIFEST_FILE)["training"]
    selected = cohort["pool"][:frozen["bronze_rows"]]
    if (id_hash(cohort["core"]) != frozen["core_ids_sha256"]
            or id_hash(selected) != frozen["bronze_ids_sha256"]):
        raise ValueError("Reconstructed Student fitting cohort differs from the release")
    return cohort["pool"], selected
