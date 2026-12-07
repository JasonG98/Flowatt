#!/bin/bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

failures=0
fail() {
  printf 'INVARIANT FAILED: %s\n' "$1" >&2
  failures=$((failures + 1))
}

# 1. Zero third-party dependencies.
if grep -n '\.package(' Package.swift >/dev/null 2>&1; then
  fail "Package.swift must not declare third-party .package(...) dependencies"
fi
if [[ -n "$(git ls-files Package.resolved 2>/dev/null || true)" ]]; then
  fail "Package.resolved must not be tracked (zero third-party dependencies)"
fi

# 2. Single Swift Package build graph (no second xcodeproj build graph).
extra_projects="$(find . -maxdepth 3 \( -name '*.xcodeproj' -o -name '*.xcworkspace' \) -not -path './.swiftpm/*' -not -path './.build/*' -not -path './dist/*')"
if [[ -n "$extra_projects" ]]; then
  fail "Do not add xcodeproj/xcworkspace build graphs outside .swiftpm: $extra_projects"
fi

# 3. AppKit-only UI (never reintroduce SwiftUI).
swiftui_hits="$(grep -rnE '(^|[[:space:]])import[[:space:]]+SwiftUI\b|\bNSHosting(View|Controller)\b' App Packages Helper Tools Tests Package.swift | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' || true)"
if [[ -n "$swiftui_hits" ]]; then
  fail "SwiftUI is forbidden; keep UI strictly AppKit: $swiftui_hits"
fi

# 4. Zero network requests / telemetry.
network_hits="$(grep -rnE '(^|[[:space:]])import[[:space:]]+(Network|WebKit|CFNetwork)\b|\b(URLSession|NWConnection|NSURLConnection)\b' App Packages Helper Tools | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' || true)"
if [[ -n "$network_hits" ]]; then
  fail "Zero network requests / telemetry allowed: $network_hits"
fi

# 5. Module import boundaries.
for target_dir in Packages/FlowattCore Packages/FlowattShared; do
  bad_imports="$(grep -rnE '^[[:space:]]*import[[:space:]]+' "$target_dir" | grep -vE ':[[:space:]]*import[[:space:]]+Foundation([[:space:]]|$)' || true)"
  if [[ -n "$bad_imports" ]]; then
    fail "$target_dir may only import Foundation: $bad_imports"
  fi
done

iokit_leaks="$(grep -rnE '(^[[:space:]]*import[[:space:]]+IOKit\b|#include[[:space:]]*<IOKit/)' App Helper Tools Packages/FlowattCore Packages/FlowattShared || true)"
if [[ -n "$iokit_leaks" ]]; then
  fail "IOKit is only allowed in FlowattPlatform and FlowattC: $iokit_leaks"
fi

flowattc_leaks="$(grep -rnE '^[[:space:]]*import[[:space:]]+FlowattC\b' App Helper Tools Packages/FlowattCore Packages/FlowattShared || true)"
if [[ -n "$flowattc_leaks" ]]; then
  fail "FlowattC may only be imported by FlowattPlatform: $flowattc_leaks"
fi

# 6. Single NSStatusItem confined to StatusItemController.
status_item_hits="$(grep -rn 'statusItem(' App || true)"
status_item_count="$(printf '%s\n' "$status_item_hits" | grep -c . || true)"
if [[ "$status_item_count" -ne 1 ]] || ! printf '%s\n' "$status_item_hits" | grep -q '^App/Support/StatusItemController\.swift:'; then
  fail "Keep exactly one NSStatusItem in App/Support/StatusItemController.swift (found $status_item_count): $status_item_hits"
fi

# 7. XPC helper protocol surface and SMC write boundaries.
protocol_methods="$(sed -n '/protocol FlowattHelperProtocol/,/^}/p' Packages/FlowattShared/HelperProtocol.swift | sed -nE 's/^[[:space:]]*func[[:space:]]+([A-Za-z0-9_]+)\(.*/\1/p' | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
if [[ "$protocol_methods" != "requestMaximum restoreAutomatic readStatus" ]]; then
  fail "FlowattHelperProtocol must expose only requestMaximum, restoreAutomatic, readStatus (found: '$protocol_methods')"
fi
if grep -rnE 'public[[:space:]]+func[[:space:]]+write\(' Packages/FlowattPlatform/SMCClient.swift >/dev/null 2>&1; then
  fail "SMCClient.write must remain internal to FlowattPlatform (no arbitrary SMC writes)"
fi
if grep -rn 'SMCWriteSource' App Tools >/dev/null 2>&1; then
  fail "App and Tools must not reference SMCWriteSource"
fi
if ! grep -q 'setConnectionCodeSigningRequirement(' Helper/FlowattHelper.swift; then
  fail "FlowattHelper must enforce XPC peer code signing requirement"
fi
if ! grep -q 'setCodeSigningRequirement(' App/Services/HelperClient.swift; then
  fail "HelperClient must enforce XPC peer code signing requirement"
fi

# 8. Every @unchecked Sendable must document its synchronization boundary immediately above or inline.
while IFS= read -r match; do
  [[ -n "$match" ]] || continue
  file="${match%%:*}"
  rest="${match#*:}"
  line_no="${rest%%:*}"
  line_text="${rest#*:}"
  prev_no=$((line_no - 1))
  prev_text=""
  if (( prev_no >= 1 )); then
    prev_text="$(sed -n "${prev_no}p" "$file")"
  fi
  if ! printf '%s\n%s\n' "$prev_text" "$line_text" | grep -q '//'; then
    fail "@unchecked Sendable at $file:$line_no must have an adjacent comment explaining its synchronization boundary"
  fi
done < <(grep -rn '@unchecked Sendable' App Packages Helper Tools Tests || true)

# 9. Reuse existing sampling loop; no extra timers in App.
timer_hits="$(grep -rnE '\bTimer\.scheduledTimer\b|\bTimer\(|DispatchSource\.makeTimerSource\b' App || true)"
if [[ -n "$timer_hits" ]]; then
  fail "Do not add new sampling timers in App; reuse the existing sampling loop: $timer_hits"
fi

# 10. Privacy: never read or emit serial numbers, MAC addresses, or Wi-Fi SSIDs.
privacy_hits="$(grep -rnE '\b(IOPlatformSerialNumber|kIOPlatformSerialNumberKey|IOMACAddress|CoreWLAN|CWWiFiClient|CWInterface)\b' App Packages Helper Tools || true)"
if [[ -n "$privacy_hits" ]]; then
  fail "Privacy violation (serial/MAC/SSID APIs forbidden): $privacy_hits"
fi

# 11. UserDefaults confined to Preferences.swift (no persisted history or forced fan state).
ud_leaks="$(grep -rn '\bUserDefaults\b' App Packages Helper Tools | grep -v '^App/Services/Preferences\.swift:' || true)"
if [[ -n "$ud_leaks" ]]; then
  fail "UserDefaults may only be accessed in App/Services/Preferences.swift: $ud_leaks"
fi

# 12. Local.env preservation & no sudo/sudoers/LaunchDaemons tampering in scripts.
if ! grep -qx 'Config/Local.env' .gitignore; then
  fail "Config/Local.env must remain listed in .gitignore"
fi
if [[ -n "$(git ls-files Config/Local.env 2>/dev/null || true)" ]]; then
  fail "Config/Local.env must never be tracked in git"
fi
local_env_writes="$(grep -rnE '(>|>>|tee|touch|sed[[:space:]]+-i).*Local\.env' script/*.sh | grep -v '^script/check_invariants\.sh:' || true)"
if [[ -n "$local_env_writes" ]]; then
  fail "Build scripts must never modify Config/Local.env: $local_env_writes"
fi
priv_script_hits="$(grep -rnE '(^|[[:space:];|&])sudo\b|sudoers|(^|[[:space:]"'"'"'])/Library/LaunchDaemons' script/*.sh | grep -v '^script/check_invariants\.sh:' | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"
if [[ -n "$priv_script_hits" ]]; then
  fail "Scripts must not use sudo, edit sudoers, or touch /Library/LaunchDaemons: $priv_script_hits"
fi

if (( failures > 0 )); then
  printf 'Architecture & safety invariants failed (%d issue(s)).\n' "$failures" >&2
  exit 1
fi
echo 'Architecture & safety invariants passed (12 checks).'
