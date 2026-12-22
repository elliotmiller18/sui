#!/bin/sh
# Build and test an isolated copy; always remove binaries, logs and solve outputs.
set -eu
cd "$(dirname "$0")/.."
CHECK_MODE=${1:-}
if [ "$#" -gt 1 ]; then
    echo "Usage: $0 [--preflop|--sizes|--flop|--handoff]" >&2
    exit 2
fi
case "$CHECK_MODE" in
    ""|--preflop|--sizes|--flop|--handoff) ;;
    *) echo "Usage: $0 [--preflop|--sizes|--flop|--handoff]" >&2; exit 2 ;;
esac
WORKSPACE=$(mktemp -d "${TMPDIR:-/tmp}/sui-tests.XXXXXX")
cleanup() { rm -rf "$WORKSPACE"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
export COPYFILE_DISABLE=1 PYTHONDONTWRITEBYTECODE=1
mkdir "$WORKSPACE/docs"
cp docs/*.md docs/*.csv "$WORKSPACE/docs/"
for path in Sources assets vendor scripts tests README.md THIRD_PARTY_NOTICES.md LICENSE; do
    if [ -e "$path" ]; then cp -R "$path" "$WORKSPACE/"; fi
done
mkdir "$WORKSPACE/tmp"
export TMPDIR="$WORKSPACE/tmp/"
export CLANG_MODULE_CACHE_PATH="$TMPDIR/clang-module-cache"
cd "$WORKSPACE"
python3 scripts/check-docs.py
./scripts/build.sh
SDK=$(xcrun --show-sdk-path)
set --
if swiftc --version | /usr/bin/grep -q 'Swift version 5.10' && [ -d /Library/Developer/CommandLineTools/SDKs/MacOSX14.4.sdk ]; then
    SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX14.4.sdk
    if [ -f build/toolchain-overlay.json ]; then
        set -- -vfsoverlay "$PWD/build/toolchain-overlay.json" -Xcc -ivfsoverlay -Xcc "$PWD/build/toolchain-overlay.json"
    fi
fi
# Compiler switches are passed explicitly so paths containing spaces stay intact.
compile_test() {
    name=$1; scope=$2; shift 2
    case "$scope" in
        core) ;;
        cache) set -- Sources/SolveCache.swift "$@" ;;
        desktop) set -- Sources/SolveCache.swift Sources/CardPicker.swift Sources/SuitBreakdown.swift \
            Sources/RangeEditor.swift Sources/SolveLibraryView.swift Sources/Commands.swift Sources/Desktop.swift "$@" ;;
    esac
    swiftc -sdk "$SDK" -module-cache-path "$TMPDIR/swift-module-cache" \
        Sources/Core.swift Sources/Preflop.swift Sources/Postflop.swift Sources/Solver.swift \
        "tests/$name.swift" "$@" -o "build/$name"
}

solver_home="$PWD/Sui.app/Contents/Resources/solver"
if [ -z "$CHECK_MODE" ]; then
    python3 tests/smoke.py
    python3 tests/packaging.py
    python3 tests/node-locking.py
    python3 tests/solver-root-reach.py
    python3 tests/solver-optimizations.py
    python3 tests/solver-flat.py
    python3 tests/solver-river-storage.py
    python3 tests/solver-preview.py

    for test in solver-budget suit-combos; do
        compile_test "$test" core "$@"
        "./build/$test"
    done
    for test in solve-cache hand-studies; do
        compile_test "$test" cache "$@"
        "./build/$test" "$solver_home"
    done
    compile_test solver-parent-host core "$@"
    python3 tests/solver-parent.py "$PWD/build/solver-parent-host"

    for test in grid-rendering history-layout; do
        compile_test "$test" desktop "$@"
        "./build/$test"
    done
    for test in range-selection node-lock-controller study-controller command-routing draft-exit solve-exit solve-storage range-browser; do
        compile_test "$test" desktop "$@"
        "./build/$test" "$solver_home"
    done
fi

if [ -z "$CHECK_MODE" ] || [ "$CHECK_MODE" = --preflop ]; then
    if [ "$CHECK_MODE" = --preflop ]; then python3 tests/smoke.py; fi
    compile_test preflop-ranges core "$@"
    ./build/preflop-ranges "$solver_home"
fi

compile_test flow-smoke core "$@"
if [ -n "$CHECK_MODE" ]; then
    ./build/flow-smoke "$CHECK_MODE"
else
    ./build/flow-smoke --sizes
    ./build/flow-smoke --flop --handoff
fi
printf 'Regression checks passed; temporary workspace will be removed.\n'
