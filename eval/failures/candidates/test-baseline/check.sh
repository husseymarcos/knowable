#!/bin/sh
# Read the first full Rails test log. 2 means no verdict.
set -eu
cd_here=$(dirname "$0")
exec python3 - "$cd_here/expect/signatures" "$@" <<'PY'
import re, sys
from pathlib import Path

if len(sys.argv) != 3 or not Path(sys.argv[2]).is_file():
    sys.exit(2)
log = Path(sys.argv[2]).read_text(errors="replace")
matches = []
for line in Path(sys.argv[1]).read_text().splitlines():
    name, pattern = line.split("|", 1)
    if re.search(pattern, log):
        matches.append(name)
if matches:
    print("failure", *matches)
    sys.exit(1)
if re.search(r"^731 runs, \d+ assertions, 0 failures, 0 errors, 0 skips$", log, re.M):
    print("pass")
    sys.exit(0)
print("incomplete or unrelated failure")
sys.exit(2)
PY
