"""Build the Web download from the Chrome Extension source."""
import argparse
from io import BytesIO
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "apps/extension"
DEST = ROOT / "apps/web/assets/demos/phishguard-chrome.zip"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    def artifacts():
        return sorted(path for path in SOURCE.iterdir()
                      if path.suffix in {".mjs", ".html", ".json", ".css", ".md"})

    if args.check:
        with ZipFile(DEST) as archive:
            if archive.namelist() != [path.name for path in artifacts()]:
                raise SystemExit("Chrome download does not contain the expected extension files")
            for path in artifacts():
                if archive.read(path.name) != path.read_bytes():
                    raise SystemExit(f"Chrome download is out of date: {path.name}")
        return

    output = BytesIO()
    with ZipFile(output, "w") as archive:
        for path in artifacts():
            archive.writestr(ZipInfo(path.name), path.read_bytes(), compress_type=ZIP_DEFLATED)
    DEST.write_bytes(output.getvalue())


if __name__ == "__main__":
    main()
