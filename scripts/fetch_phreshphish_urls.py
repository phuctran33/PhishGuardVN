"""Project URL metadata from pinned PhreshPhish Parquet shards via HTTP ranges.

Requires pyarrow and requests. HTML columns and submitted URL origins are never
requested. Keep the resulting CSV outside the repository.
"""
import argparse
import csv
import re
import struct
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryFile

import pyarrow.parquet as pq
import requests

REVISION = "eca603e0ecd4f698f8d4d226c088659e72681239"
COLUMNS = ("sha256", "url", "label", "date", "target", "lang")
SHARD = re.compile(r"(?:train|test)-[0-9]{3}")


def range_bytes(session, url, spec):
    # The range is also included in the URL to avoid intermediary range caching.
    with session.get(f"{url}?pgvn={spec}", headers={"Range": f"bytes={spec}"},
                     stream=True, timeout=(10, 45)) as response:
        response.raise_for_status()
        match = re.fullmatch(r"bytes (\d+)-(\d+)/(\d+)", response.headers.get("Content-Range", ""))
        if response.status_code != 206 or not match:
            raise ValueError("Dataset host did not honor the byte range")
        start, end, size = map(int, match.groups())
        first, last = spec.split("-")
        expected = (int(first), int(last)) if first else (size - int(last), size - 1)
        if (start, end) != expected or end - start + 1 > 16_000_000:
            raise ValueError("Unexpected byte range for URL projection")
        content = response.content
        if len(content) != end - start + 1:
            raise ValueError("Incomplete byte range")
        return start, size, content


def project(shard):
    url = f"https://huggingface.co/datasets/phreshphish/phreshphish/resolve/{REVISION}/data/{shard}.parquet"
    with requests.Session() as session, TemporaryFile() as sparse:
        _, size, footer = range_bytes(session, url, "-8")
        length, magic = struct.unpack("<I4s", footer)
        if magic != b"PAR1" or not 0 < length < min(size - 12, 1_000_000):
            raise ValueError("Unexpected dataset footer")
        start, _, metadata = range_bytes(session, url, f"{size - length - 8}-{size - 9}")
        sparse.write(b"PAR1")
        sparse.seek(start)
        sparse.write(metadata + footer)
        sparse.flush()
        schema = pq.read_metadata(sparse)
        for row_id in range(schema.num_row_groups):
            group = schema.row_group(row_id)
            for index in range(group.num_columns):
                column = group.column(index)
                if column.path_in_schema not in COLUMNS:
                    continue
                first = column.dictionary_page_offset or column.data_page_offset
                last = first + column.total_compressed_size - 1
                _, _, data = range_bytes(session, url, f"{first}-{last}")
                sparse.seek(first)
                sparse.write(data)
        sparse.flush()
        return pq.ParquetFile(sparse, pre_buffer=False).read(columns=list(COLUMNS)).to_pylist()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("shards", nargs="+")
    args = parser.parse_args()
    if any(not SHARD.fullmatch(shard) for shard in args.shards):
        parser.error("Specify shard names such as train-000 or test-000")
    with ThreadPoolExecutor(max_workers=4) as pool, args.output.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=(*COLUMNS, "shard"))
        writer.writeheader()
        for shard, rows in zip(args.shards, pool.map(project, args.shards), strict=True):
            writer.writerows(row | {"shard": shard} for row in rows)
            print(f"{shard}: {len(rows)} URL metadata rows", flush=True)


if __name__ == "__main__":
    main()
