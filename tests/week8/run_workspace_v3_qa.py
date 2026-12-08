"""Chạy lại harness v3 trên Windows mà không sửa checkout bàn giao."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

QA_ROOT = Path(__file__).resolve().parents[2]
EXPECTED = '399fd55d907904541df889b95dde357fdff978ae'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', required=True, type=Path)
    parser.add_argument('--output-dir', required=True, type=Path)
    args = parser.parse_args()
    root = args.root.resolve(strict=True)
    sha = subprocess.check_output(['git', '-C', str(root), 'rev-parse', 'HEAD'], text=True).strip()
    if sha != EXPECTED:
        raise SystemExit(f'Checkout {sha}, cần đúng {EXPECTED}; kiểm lại bản bàn giao.')
    source = (root / 'scripts/qa_brand_v3_browser.cjs').read_text(encoding='utf-8')
    old_require = "require('./qa_week8_browser.cjs')"
    new_require = f"require('{(root / 'scripts/qa_week8_browser.cjs').as_posix()}')"
    old_qr = """    await visible(page, 'https://example.com/guide');
    await visible(page, 'Dùng URL từ QR');
    await snapshot(page, 'v3-qr');
    await page.keyboard.press('Escape');
    await page.getByRole('dialog').waitFor({ state: 'detached' });"""
    new_qr = """    await visible(page, 'example.com');
    await visible(page, 'Dùng URL từ QR');
    await snapshot(page, 'v3-qr');
    await clickControl(page, 'Dùng URL từ QR');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    await visible(page, 'https://example.com/guide');"""
    old_compare = 'fs.readFileSync(path.join(root, file))'
    new_compare = "execFileSync('git', ['show', `HEAD:${file}`], { cwd: root })"
    for old, new in ((old_require, new_require), (old_qr, new_qr), (old_compare, new_compare)):
        if source.count(old) != 1:
            raise SystemExit('Harness upstream đã thay đổi; không tự áp dụng điều chỉnh.')
        source = source.replace(old, new)
    temp = Path(tempfile.mkdtemp(prefix='pgvn-workspace-v3-'))
    script = temp / 'workspace.cjs'
    script.write_text(source, encoding='utf-8')
    output = args.output_dir.resolve()
    output.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env.update(PGVN_WEB_URL='https://phishguardvn-demo.vercel.app',
               PGVN_API_URL='https://phishguardvn-api.onrender.com',
               PGVN_INSPECTION_V3='1', PGVN_EVIDENCE_DIR=str(output),
               NODE_PATH=str(QA_ROOT / 'tests/week7/node_modules'))
    if os.name == 'nt':
        env['NODE_OPTIONS'] = f"--require={QA_ROOT.joinpath('tests/week8/windows_tmp_compat.cjs').as_posix()}"
        git_tools = Path(r'C:\Program Files\Git\usr\bin')
        if git_tools.is_dir():
            env['PATH'] = str(git_tools) + os.pathsep + env['PATH']
    print(f'Harness: {script}; evidence: {output}', flush=True)
    raise SystemExit(subprocess.call(['node', str(script)], cwd=root, env=env))


if __name__ == '__main__':
    main()
