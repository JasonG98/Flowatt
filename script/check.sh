#!/bin/bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
bash -n script/build_and_run.sh script/check.sh script/signing.sh script/tests/signing.sh
plutil -lint Config/Info.plist Config/io.flowatt.helper.plist
bash script/tests/signing.sh
swift test "$@"
git diff --check
