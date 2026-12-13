#!/usr/bin/env bash
#
# mayhem/test.sh — known-answer self-test of the OpenRV parsers the fuzz targets cover.
# mayhem/build.sh builds mayhem/build/openrv_selftest with normal flags; it writes GTO files
# (compressed, binary, text) with Gto::Writer and reads them back with Gto::RawDataBaseReader,
# reads a known .cube LUT with LUT::readFile and a known .cdl with CDL::readCDL, round-trips a
# known image through the DPX, Cineon and Targa readers/writers, and prints
# what it parsed. Each line is compared to its expected value.
#
# It then runs upstream's own Mu test suite the way src/bin/mu/mu-interp/CMakeLists.txt registers it
# with ctest: `mu-interp -help`, and `mu-interp -main test/<name>.mu` for every test/*.mu with
# MU_MODULE_PATH set to the test dir. mu-interp exits 0 even when a test's assert() fails or it throws
# (it prints `result => exception: ...`), so a test passes only if it exits 0 AND prints no exception.
# Upstream's other ctest entries are not run: CrashHandler, QFont, IPCore and LoadingSharedLibraries
# need Qt or the rv app, and FastMemcpyTest is a timing benchmark with no assertions.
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

BIN="$SRC/mayhem/build/openrv_selftest"
MU="$SRC/mayhem/build/mu-interp"
MUTESTS="$SRC/src/bin/mu/mu-interp/test"
for b in "$BIN" "$MU"; do
  if [ ! -x "$b" ]; then
    echo "missing $b — mayhem/build.sh did not build it" >&2
    emit_ctrf "openrv-selftest+mu-interp" 0 1
    exit 1
  fi
done

scratch="$(mktemp -d "${TMPDIR:-/tmp}/openrv-selftest.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
out="$("$BIN" "$scratch" 2>/dev/null)"

GTO='object=shape:polygon:2 points.position[10]sum=55 points.ids[10]sum=550'
expected=(
  "gto-compressed open=1 $GTO"
  "gto-binary open=1 $GTO"
  "gto-text open=1 $GTO"
  "container n=1 shape:polygon:2 points/2"
  "lut dims=3,2,2,2 n=24 last=0.5,0.25,0.125"
  "cdl n=1 slope=1.5,1.25,0.75 offset=0.1,-0.2,0.3 power=2,1,0.5 sat=0.8"
  "dpx info=4x2x3 n=1 plane=4x2x3:2 sum=2760"
  "cin info=4x2x3 n=1 plane=4x2x3:2 sum=2760"
  "tga info=4x2x3 n=1 plane=4x2x4:1 sum=4800"
)
passed=0 failed=0
for exp in "${expected[@]}"; do
  if grep -qxF -- "$exp" <<<"$out"; then
    passed=$((passed + 1)); echo "PASS: $exp"
  else
    failed=$((failed + 1)); echo "FAIL: expected line: $exp"
  fi
done
[ "$failed" -eq 0 ] || { echo "--- self-test output ---"; echo "$out"; }

# upstream's ctest "mu-interp": -help must print the usage
if "$MU" -help 2>&1 | grep -q -- '-main'; then
  passed=$((passed + 1)); echo "PASS: mu-interp -help"
else
  failed=$((failed + 1)); echo "FAIL: mu-interp -help"
fi
# upstream's ctest "mu-interp <name>.mu"
shopt -s nullglob
mufiles=("$MUTESTS"/*.mu)
[ "${#mufiles[@]}" -gt 0 ] || { echo "FAIL: no Mu tests under $MUTESTS"; failed=$((failed + 1)); }
for t in "${mufiles[@]}"; do
  name="mu-interp $(basename "$t")"
  log="$scratch/$(basename "$t").log"
  ( cd "$scratch" && MU_MODULE_PATH="$MUTESTS" "$MU" -main "$t" ) >"$log" 2>&1
  rc=$?
  if [ "$rc" -eq 0 ] && ! grep -q '=> exception' "$log"; then
    passed=$((passed + 1)); echo "PASS: $name"
  else
    failed=$((failed + 1)); echo "FAIL: $name (exit $rc)"; tail -n 20 "$log"
  fi
done
emit_ctrf "openrv-selftest+mu-interp" "$passed" "$failed"
