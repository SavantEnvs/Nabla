#!/usr/bin/env bash
# mayhem/test.sh — functional oracle for Nabla's archive loaders (upstream ships no Linux-runnable tests).
# Runs mayhem/out/archive_list (built by build.sh with normal flags) over committed archives and diffs
# its listing — entry paths, sizes, and an FNV-1a hash of each decompressed entry (ZIP stored/deflate/
# bzip2, GZIP) or entry offsets (TAR) — against golden files whose hashes were checked against Python's
# zipfile/gzip. A truncated ZIP must be rejected.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SRC:=/mayhem}"
cd "$SRC"

emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

TOOL="$SRC/mayhem/out/archive_list"
if [ ! -x "$TOOL" ]; then
  echo "test.sh: $TOOL missing — run mayhem/build.sh first" >&2
  emit_ctrf "archive-golden" 0 1
  exit 1
fi
D="$SRC/mayhem/testdata"
passed=0 failed=0
for t in zip:sample.zip zip:sample.gz tar:sample.tar; do
  kind="${t%%:*}" f="${t#*:}"
  if out="$("$TOOL" "$kind" "$D/$f")" && [ "$out" = "$(cat "$D/$f.expected")" ]; then
    echo "PASS $f"; passed=$((passed+1))
  else
    echo "FAIL $f"; diff <(printf '%s\n' "$out") "$D/$f.expected" | head -20; failed=$((failed+1))
  fi
done
# a truncated archive must be rejected: exit 1 and an empty listing
out="$("$TOOL" zip "$D/truncated.zip")"; rc=$?
if [ "$rc" -eq 1 ] && [ "$out" = "digest 0000000000000000" ]; then
  echo "PASS truncated.zip rejected"; passed=$((passed+1))
else
  echo "FAIL truncated.zip (rc=$rc): $out"; failed=$((failed+1))
fi
emit_ctrf "archive-golden" "$passed" "$failed"
