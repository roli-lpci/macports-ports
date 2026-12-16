#!/bin/bash
set -euo pipefail

prefix=${1:?usage: verify-cli.sh PREFIX}
cd "$(dirname "$0")"
mkdir -p clean-home
printf '{this is not JSON\n' > invalid.json
sandbox='(version 1) (allow default) (deny network*)'
clean_run() {
    /usr/bin/env -i HOME="$PWD/clean-home" PATH="$prefix/bin:/usr/bin:/bin" TMPDIR="$PWD/clean-home" LANG=C \
        /usr/bin/sandbox-exec -p "$sandbox" "$@"
}

resolved=$(clean_run /bin/sh -c 'command -v hermes-rubric')
printf 'PATH resolves %s\n' "$resolved"
test "$resolved" = "$prefix/bin/hermes-rubric"
version=$(clean_run hermes-rubric --version)
printf '%s\n' "$version"
test "$version" = 'hermes-rubric 1.3.2'

# A blocked loopback connect distinguishes the sandbox from an unavailable host.
clean_run /usr/bin/python3 - <<'PYTHON'
import errno
import socket

with socket.socket() as connection:
    try:
        connection.connect(('127.0.0.1', 1))
    except PermissionError as exc:
        assert exc.errno in (errno.EPERM, errno.EACCES), exc
        print('The macOS sandbox denied a loopback TCP connection')
    else:
        raise SystemExit('Network-denial control unexpectedly connected')
PYTHON
clean_run hermes-rubric render assessment.json --out assessment.md
clean_run hermes-rubric render assessment.json --out assessment-repeat.md
clean_run hermes-rubric render - < assessment.json > assessment-stdin.md
cmp assessment.md assessment-repeat.md
cmp assessment.md assessment-stdin.md
printf 'Offline file, repeated file and stdin reports identical\n'

/usr/bin/python3 - <<'PY'
from pathlib import Path

report = Path('assessment.md').read_text()
for expected in (
    '**Status:** partial', '**Bytes inspected:** 140 / 200',
    '**Sources considered:** 1 / 2', 'The afternoon export was outside the reviewed batch',
    'Uninspected material is not evidence of an absent feature or defect',
    '**Aggregate:** 6.0 / 10.0', r'checks\.out:3: two rows matched',
    r'inventory\.txt:7: morning batch only', '**Hedged:** yes', 'synthetic-inventory-fixture',
    'inventory-fixture-rubric', '2026-01-01T00:00:00Z',
):
    assert expected in report, expected
assert report.index('**Status:** partial') < report.index('**Aggregate:')
print('Coverage, citations, score, hedge and receipt matched the saved assessment')
PY

status=0
clean_run hermes-rubric render invalid.json --out invalid-output.md > invalid.stdout 2> invalid.stderr || status=$?
test "$status" -eq 2
test ! -e invalid-output.md
test ! -s invalid.stdout
/usr/bin/grep -F 'ERROR rendering assessment' invalid.stderr
status=0
clean_run hermes-rubric render invalid.json --out assessment-repeat.md > invalid-existing.stdout 2> invalid-existing.stderr || status=$?
test "$status" -eq 2
cmp assessment.md assessment-repeat.md
printf 'Invalid JSON exit 2 and preserved absent and existing output\n'
/usr/bin/shasum -a 256 assessment.json assessment.md assessment-repeat.md assessment-stdin.md
