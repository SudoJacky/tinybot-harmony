"""Count rows, empty cells and irregular records without loading the entire CSV."""
import csv
import json
import os

options = json.loads(os.environ.get("TINYBOT_ARGS", "{}"))
with open("input", encoding="utf-8-sig", newline="") as source:
    reader = csv.reader(source, delimiter=options.get("delimiter", ","), strict=True)
    columns = next(reader, [])
    if not 1 <= len(columns) <= 64:
        raise ValueError("Expected a header of 1 to 64 columns")
    empty = [0] * len(columns)
    rows = irregular = 0
    for row in reader:
        rows += 1
        irregular += len(row) != len(columns)
        for i in range(len(columns)):
            if i >= len(row) or not row[i].strip():
                empty[i] += 1
print(json.dumps({"rows": rows, "irregular": irregular, "columns": [
    {"name": name[:40], "empty": empty[i]} for i, name in enumerate(columns)
]}, ensure_ascii=False))
