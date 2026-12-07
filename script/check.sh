#!/bin/bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Formatting gate. `--strict` is required: without it `swift format lint` reports findings as
# warnings but still exits 0, so the check would be a no-op (review P3-9).
swift format lint --strict --recursive App Packages Helper Tools Tests Package.swift

bash -n script/build_and_run.sh script/check.sh script/check_invariants.sh \
  script/clean.sh script/create_signing_identity.sh script/local_sign_app.sh script/release.sh \
  script/signing.sh script/tests/clean.sh script/tests/signing.sh
plutil -lint Config/Info.plist Config/io.flowatt.helper.plist
ruby -c Casks/flowatt.rb >/dev/null
bash script/check_invariants.sh
bash script/tests/signing.sh
bash script/tests/clean.sh

# Whitespace gate. `git diff --check` alone only covers unstaged changes, so staged and
# untracked changes are handled separately (review P3-9).
git diff --check
git diff --cached --check
untracked="$(git ls-files --others --exclude-standard)"
if [[ -n "$untracked" ]]; then
  printf '警告：以下未跟踪文件不受空白检查覆盖：\n%s\n' "$untracked" >&2
fi

swift test "$@"
