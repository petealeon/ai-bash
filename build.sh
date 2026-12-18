#!/usr/bin/env bash
set -euo pipefail

# AI BASH — build helper. Run from anywhere.
#
#   ./build.sh            release build (-o:speed)
#   ./build.sh debug      debug build
#   ./build.sh check      compile-check only
#   ./build.sh autotest   build the headless smoke test -> ./ai_bash_autotest
#   ./build.sh clean      remove the binaries

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$ROOT/src"
BIN="$ROOT/ai_bash"

# Odin uses clang as its linker driver on Linux. If clang is absent but gcc is
# present (e.g. a minimal install), fall back to the tools/clang shim.
if ! command -v clang >/dev/null 2>&1 && command -v gcc >/dev/null 2>&1; then
	export PATH="$ROOT/tools:$PATH"
fi

case "${1:-release}" in
release)
	odin build "$SRC" -o:speed -out:"$BIN"
	echo "built: $BIN"
	;;
debug)
	odin build "$SRC" -out:"$BIN"
	echo "built: $BIN"
	;;
check)
odin check "$SRC"
echo "check: ok"
;;
autotest)
odin build "$SRC" -define:AUTOTEST=true -o:speed -out:"${BIN}_autotest"
echo "built: ${BIN}_autotest"
;;
clean)
rm -f "$BIN" "${BIN}_autotest"
echo "clean: ok"
;;
*)
echo "usage: $0 [release|debug|check|autotest|clean]" >&2
	exit 1
	;;
esac
