#!/bin/bash
# What the night run on kuhy's PC checks. Every check runs; the red ones are named at the end.
set -euo pipefail
cd "$(dirname "$0")/.."
red=()
run() {
    local name=$1
    shift
    echo "== $name"
    "$@" || red+=("$name")
}

run analyze flutter analyze
run format dart format --output=none --set-exit-if-changed lib bin test tool
run test flutter test --coverage --reporter=compact
run coverage scripts/check_coverage.sh
run md-naming bash "$HOME/src/utils/scripts/check_md_naming.sh" --all

if ((${#red[@]})); then
    echo "red: ${red[*]}" >&2
    exit 1
fi
