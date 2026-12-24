#!/bin/sh
# Build and test a temporary copy, leaving the working tree alone.
# Usage: scripts/test.sh [TEST...]   Names are listed below; the default is all.
set -eu
cd "$(dirname "$0")/.."
TESTS=${*:-solver-engine flow-streets flow-sizes solve-exit solve-storage node-lock-controller solver-parent \
    preflop-ranges packaging smoke solver-budget suit-combos solve-cache hand-studies grid-rendering history-layout \
    range-selection range-browser study-controller command-routing draft-exit}

WORKSPACE=$(mktemp -d "${TMPDIR:-/tmp}/sui-tests.XXXXXX")
trap 'rm -rf "$WORKSPACE"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
export COPYFILE_DISABLE=1 PYTHONDONTWRITEBYTECODE=1
mkdir "$WORKSPACE/docs" "$WORKSPACE/tmp"
cp docs/*.md "$WORKSPACE/docs/"
cp -R Sources assets vendor scripts tests README.md THIRD_PARTY_NOTICES.md "$WORKSPACE/"
cd "$WORKSPACE"
export TMPDIR="$WORKSPACE/tmp/" CLANG_MODULE_CACHE_PATH="$WORKSPACE/tmp/clang-modules"

python3 scripts/check-docs.py
./scripts/build.sh
# The app without its entry point, for the Swift tests to link.
mkdir build/app build/logs
find Sources -name '*.swift' ! -name main.swift -exec ./scripts/swiftc.sh -parse-as-library -enable-testing \
    -module-name Sui -emit-module -emit-module-path build/app/Sui.swiftmodule -emit-library -static -o build/app/libSui.a {} +

export SOLVER="$PWD/Sui.app/Contents/Resources/solver"
# shellcheck disable=SC2016
printf '%s\n' $TESTS | xargs -P 4 -n 1 sh -c '
    compile() { ./scripts/swiftc.sh -parse-as-library -I build/app -L build/app -lSui "tests/$1.swift" -o "build/$2"; }
    run() {
        case $1 in
            solver-parent) compile solver-parent-host solver-parent-host && python3 tests/solver-parent.py "$PWD/build/solver-parent-host" ;;
            flow-sizes) compile flow-smoke "$1" && "build/$1" --sizes ;;
            flow-streets) compile flow-smoke "$1" && "build/$1" ;;
            *) if [ -f "tests/$1.py" ]; then python3 "tests/$1.py"
               else compile "$1" "$1" && "build/$1" "$SOLVER"; fi ;;
        esac
    }
    start=$(date +%s)
    if run "$1" > "build/logs/$1" 2>&1; then echo "ok   $1 ($(($(date +%s) - start))s)"
    else echo "FAIL $1"; cat "build/logs/$1"; exit 1; fi
' sh
echo 'All tests passed.'
