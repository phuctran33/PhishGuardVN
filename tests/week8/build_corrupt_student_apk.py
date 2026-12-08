"""Build a QA-only APK with a damaged or missing Student asset, then restore it."""

import argparse
import hashlib
import shutil
import subprocess
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--flutter", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--fault", choices=("corrupt", "missing"), default="corrupt")
    args = parser.parse_args()
    app = args.app.resolve()
    model = app / "assets/student_mlp.json.gz"
    apk = app / "build/app/outputs/flutter-apk/app-debug.apk"
    output = args.output.resolve()
    if output == apk.resolve() or output == model.resolve():
        parser.error("Output must differ from the source asset and Flutter build APK")
    data = model.read_bytes()
    previous_apk = apk.read_bytes() if apk.is_file() else None
    if not data:
        parser.error("Student asset is empty")
    damaged = bytearray(data)
    damaged[len(damaged) // 2] ^= 1
    try:
        if args.fault == "missing":
            model.unlink()
        else:
            model.write_bytes(damaged)
        subprocess.run([str(args.flutter.resolve()), "build", "apk", "--debug", "--no-pub"], cwd=app, check=True)
        output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(apk, output)
        print("QA APK SHA-256:", hashlib.sha256(output.read_bytes()).hexdigest())
    finally:
        model.write_bytes(data)
        if previous_apk is not None:
            apk.write_bytes(previous_apk)
        elif apk.exists():
            apk.unlink()
        print("Student asset restored:", hashlib.sha256(model.read_bytes()).hexdigest() == hashlib.sha256(data).hexdigest())


if __name__ == "__main__":
    main()
