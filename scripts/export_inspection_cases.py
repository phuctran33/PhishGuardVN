"""Xuất bộ ca đối chiếu Brand Detector / URL X-Ray cho bản Dart (Android).

Nguồn chuẩn là `phishguard_vn.url_inspection.inspect_url` (cùng hàm endpoint /inspect dùng).
Kết quả ghi vào mobile/packages/phishguard_features/test/fixtures/inspection_cases.json;
test Dart `inspection_test.dart` so từng trường với file này.

Chạy từ gốc repo:  python scripts/export_inspection_cases.py
Khi sửa brand_reference_v1.csv, parser hoặc quy tắc brand: chạy lại và xem diff.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

from phishguard_vn.brand_features import load_reference
from phishguard_vn.url_inspection import inspect_url

OUT = Path("mobile/packages/phishguard_features/test/fixtures/inspection_cases.json")

# (tên ca, URL). Chỉ dùng URL hợp lệ; URL lỗi do parser xử lý (test parity có sẵn).
CASES = [
    ("official_vietcombank", "https://www.vietcombank.com.vn/"),
    ("brand_in_subdomain_fake", "https://vietcombank.com.vn.example.com/login"),
    ("brand_in_path_only", "https://example.com/vietcombank?login=1"),
    ("typo_vietcombnak", "https://vietcombnak.com/"),
    ("homoglyph_vietc0mbank", "https://vietc0mbank.top/"),
    ("idna_bucher", "https://bücher.de/Path"),
    ("ipv4_login", "http://127.0.0.1/login"),
    ("ipv6_loopback", "http://[::1]/"),
    ("bare_domain_scheme_added", "EXAMPLE.com/Login?Q=A"),
    ("brand_domain_login_top", "https://vietcombank-login.top/verify"),
    ("official_with_susp_path", "https://www.vietcombank.com.vn/dangnhap"),
    ("susp_subdomain_other_brand", "https://secure-vietinbank.example.org/otp"),
    ("official_prefix_evil_suffix", "https://www.vietcombank.com.vn.evil.top/xacminh"),
    ("official_suffix_gov_vn", "https://dichvucong.hanoi.gov.vn/"),
    ("typo_ignore_vinaphone", "https://vinhphong.vn/"),
    ("no_brand_plain", "https://example.com/"),
    ("two_brands_in_url", "https://momo.example.net/vietinbank"),
]


def main() -> int:
    ref = load_reference()
    cases = []
    for name, url in CASES:
        r = inspect_url(url)
        matches = []
        for m in r["matches"]:
            item = {k: m[k] for k in ("rule", "brand_id", "brand_name", "key", "text", "value")}
            if "distance" in m:
                item["distance"] = m["distance"]
            matches.append(item)
        cases.append(
            {
                "name": name,
                "url": url,
                "expected": {
                    "hostname": r["hostname"],
                    "registrable_domain": r["registrable_domain"],
                    "subdomain": r["subdomain"],
                    "path": r["path"],
                    "is_ip": r["is_ip"],
                    "scheme_was_added": r["scheme_was_added"],
                    "official_brand_ids": r["official_brand_ids"],
                    "features": r["features"],
                    "matches": matches,
                },
            }
        )
    doc = {
        "schema": "inspection-cases-v1",
        "source": "phishguard_vn.url_inspection.inspect_url",
        "reference_sha256": ref.sha256,
        "reference_brands": len(ref.brands),
        "cases": cases,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Đã ghi {len(cases)} ca vào {OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
