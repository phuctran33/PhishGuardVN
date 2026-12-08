"""Tái dùng harness tuần 7 để kiểm Student Android từ commit 1573b5e."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile

QA = Path(__file__).resolve().parents[2]
OLD = '16c9c24072bc73628eae905256021eb24dfb4aa4'
NEW = '1573b5e8eda7ebb2a50e9d25fb3badf003cb85cc'


def replace_once(text: str, old: str, new: str) -> str:
    if text.count(old) != 1:
        raise SystemExit(f'Harness gốc đã thay đổi: {old}; cần kiểm trước khi chạy.')
    return text.replace(old, new, 1)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--android-root', type=Path, required=True)
    parser.add_argument('--student-root', type=Path, required=True)
    parser.add_argument('--work-dir', type=Path, required=True, help='Thư mục tạm trên cùng ổ với PUB_CACHE')
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--adb', required=True)
    parser.add_argument('--flutter', required=True)
    parser.add_argument('--device', default='emulator-5554')
    args = parser.parse_args()
    args.work_dir.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix='pgvn-student-w9-', dir=args.work_dir.resolve()))
    harness = work / 'harness'
    old_qa = 'qa = Path(__file__).resolve().parents[2]'
    old_harness = 'qa / "tests/week7/.student_mlp_android_harness"'
    files = QA / 'tests/week7'
    prepare = (files / 'prepare_student_mlp_runtime.py').read_text(encoding='utf-8')
    prepare = replace_once(prepare, OLD, NEW)
    prepare = replace_once(prepare, old_qa, f'qa = Path({str(QA)!r})')
    prepare = replace_once(prepare, old_harness, f'Path({str(harness)!r})')
    prepare = replace_once(prepare, 'str(target.relative_to(qa))', 'str(target)')
    (work / 'prepare_student_mlp_runtime.py').write_text(prepare, encoding='utf-8')
    runner = (files / 'run_student_mlp_android.py').read_text(encoding='utf-8')
    runner = replace_once(runner, old_qa, f'qa = Path({str(QA)!r})')
    runner = replace_once(runner, old_harness, f'Path({str(harness)!r})')
    (work / 'run_student_mlp_android.py').write_text(runner, encoding='utf-8')
    env = dict(os.environ, PYTHONIOENCODING='utf-8')
    subprocess.run([sys.executable, str(work / 'prepare_student_mlp_runtime.py'),
                    '--android-root', str(args.android_root.resolve()),
                    '--student-root', str(args.student_root.resolve())], check=True, env=env)
    test = harness / 'test/student_mlp_tests.dart'
    text = test.read_text(encoding='utf-8')
    for old, new in [
        ('runtime.classifier.runtimeType', 'runtime.teacherClassifier.runtimeType'),
        ('real bootstrap preserves Teacher default and loads experimental Student', 'real bootstrap loads Teacher and Student'),
        ('teacher_default_student_optional', 'teacher_and_student_loaded'),
        ('checks.length == 16', 'checks.length == 14'),
    ]:
        text = replace_once(text, old, new)
    marker = '  Future<void> enterAndAnalyze'
    if text.count(marker) != 1:
        raise SystemExit('Không tìm thấy điểm tách widget tests tuần 7.')
    # Widget tests cũ phụ thuộc UI tuần 7. UI tuần 9 được kiểm riêng trên APK.
    test.write_text(text[:text.index(marker)] + '}\n', encoding='utf-8')
    subprocess.run([args.flutter, 'pub', 'get'], cwd=harness, check=True, env=env)
    print(f'Harness QA: {harness}', flush=True)
    result = subprocess.run([sys.executable, str(work / 'run_student_mlp_android.py'),
                             '--android-root', str(args.android_root.resolve()), '--adb', args.adb,
                             '--flutter', args.flutter, '--device', args.device, '--phase', 'integration',
                             '--output', str(args.output.resolve())], env=env)
    raise SystemExit(result.returncode)


if __name__ == '__main__':
    main()
