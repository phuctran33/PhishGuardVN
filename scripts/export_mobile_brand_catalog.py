"""Export presentation evidence only. The offline E2 reference is a separate asset."""
import argparse
import json
from pathlib import Path

from phishguard_vn.inspection_catalog import _PRIVATE_PSL
from phishguard_vn.inspection_catalog_v3 import CATALOG_VERSION, ENGINE_VERSION, RESOURCE_DIR, load_catalog_v3
from phishguard_vn.url_inspection_v3 import _COMPOUND_CUES, _CREDENTIAL_CUES, _CUES
from phishguard_vn.url_parser import _EXTRACT

TARGET = Path(__file__).resolve().parents[1] / "mobile/app/assets/brand_catalog_offline.json"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    catalog = load_catalog_v3()
    snapshot = {
        "version": CATALOG_VERSION,
        "inspection_engine_version": ENGINE_VERSION + "+offline",
        "sha256": catalog.sha256,
        "brands": {key: [brand.name, brand.domains] for key, brand in sorted(catalog.brands.items())},
        "owners": catalog.owners,
        "aliases": {key: [[a.brand_id, a.specific] for a in values] for key, values in catalog.aliases.items()},
        "terms": sorted(_CUES),
        "compounds": _COMPOUND_CUES,
        "credential_terms": sorted(_CREDENTIAL_CUES),
        "near_deletions": catalog.deletions,
        "skeletons": catalog.skeletons,
        "confusables": catalog.unicode.mapping,
        "unicode_license": (RESOURCE_DIR / "inspection_unicode_LICENSE.txt").read_text(encoding="utf-8"),
        "private_suffixes": sorted(set(_PRIVATE_PSL.tlds) - set(_EXTRACT.tlds)),
    }
    data = (json.dumps(snapshot, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n").encode()
    if args.check:
        if TARGET.read_bytes() != data:
            raise SystemExit("Android presentation catalog differs from the verified API catalog")
        print(f"{len(catalog.brands)} matching brands, catalog {CATALOG_VERSION}, {catalog.sha256}")
    else:
        TARGET.write_bytes(data)


if __name__ == "__main__":
    main()
