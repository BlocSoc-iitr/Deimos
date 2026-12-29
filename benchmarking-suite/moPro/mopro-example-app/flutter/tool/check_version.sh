#!/bin/bash
# On GitHub, HEAD is the PR merged into dev, and HEAD^ is dev without it.
set -euo pipefail
cd "$(dirname "$0")/../../.."
app=(. ':!*.md' ':!*/test/*' ':!*/tests/*' ':!*/tool/*')

version() { git show "$1:./mopro-example-app/flutter/lib/models/benchmark_item.dart" | sed -n 's/.*benchmarkVersion = \([0-9]*\);.*/\1/p'; }
old=$(version HEAD^)
new=$(version HEAD)

if ((new > old)) || git diff --quiet HEAD^ HEAD -- "${app[@]}"; then exit; fi
# A reason given before the last change to the app doesn't cover that change.
last=$(git log -1 --no-merges --format=%H HEAD^..HEAD -- "${app[@]}")
if git log --format=%B HEAD ^HEAD^ "^$last^" | grep '^Same numbers: .'; then exit; fi

echo "::error::This changes the app, but benchmarkVersion is ${new:-missing} and was ${old:-missing}."
echo "If a result can come out different now, raise it in lib/models/benchmark_item.dart and backend/config/constants.js."
echo "If none can, say why: git commit --allow-empty -m 'Same numbers: only a button moves'"
exit 1
