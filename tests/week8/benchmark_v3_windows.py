"""Run the handed-over v3 fixture on Windows; peak RSS is not measured."""

import argparse
import importlib.util
import json
import os
import sys
import types
from pathlib import Path


class UnavailableMemory:
    def __mul__(self, _other):
        return None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--rounds", type=int, default=1)
    args = parser.parse_args()
    if os.name != "nt":
        parser.error("This adapter is only for Windows; use the upstream script elsewhere")
    if args.rounds < 1:
        parser.error("--rounds must be positive")
    root = args.root.resolve()
    sys.path.insert(0, str(root / "src"))
    script = root / "scripts/benchmark_brand_inspection_v3.py"
    fake_resource = types.ModuleType("resource")
    fake_resource.RUSAGE_SELF = 0
    fake_resource.getrusage = lambda _: types.SimpleNamespace(ru_maxrss=UnavailableMemory())
    previous = sys.modules.get("resource")
    try:
        sys.modules["resource"] = fake_resource
        spec = importlib.util.spec_from_file_location("qa_v3_upstream", script)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    finally:
        if previous is None:
            sys.modules.pop("resource", None)
        else:
            sys.modules["resource"] = previous
    result = module.run(args.rounds)
    result["ru_maxrss_note"] = "Not measured on Windows; null is not a zero measurement."
    result["qa_rounds"] = args.rounds
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("Wrote", args.output, "(peak RSS not measured)")


if __name__ == "__main__":
    main()
