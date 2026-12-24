#!/bin/bash
# Fails unless every line of lib/ was run by the last
# `flutter test --coverage`. Files with no line in the report must hold no code
# that could run (only constants, exports or an interface).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
report=coverage/lcov.info
[[ -s $report ]] || {
    echo "no $report: run flutter test --coverage first" >&2
    exit 1
}

gaps=$(awk -F: '/^SF/{f=$2} /^DA/{split($2,a,","); if (a[2]==0) print f":"a[1]": never run"}' "$report")
while IFS= read -r file; do
    grep -qE '=>|\) (async )?\{' "$file" && gaps+=$'\n'"$file: no test loads it"
done < <(comm -23 <(find lib -name '*.dart' | sort) <(sed -n 's/^SF://p' "$report" | sort))

if [[ -n $gaps ]]; then
    sed '/^$/d' <<<"$gaps" >&2
    exit 1
fi
echo "coverage: every line of lib/ is run ($(grep -c '^DA' "$report") lines)"
