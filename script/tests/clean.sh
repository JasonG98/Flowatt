#!/bin/bash
# clean.sh 的行为检查：已注册助手时拒绝清理、默认只清开发残留、--all 才删签名钥匙串。
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/script" "$fixture/bin" "$fixture/dist" \
  "$fixture/home/Library/Preferences" "$fixture/home/Library/Caches" \
  "$fixture/home/Library/Keychains"
cp script/clean.sh "$fixture/script/clean.sh"
chmod +x "$fixture/script/clean.sh"

# 用桩隔离系统状态：launchctl 默认报告未注册，pgrep 报告无进程，defaults 不碰真实偏好。
cat > "$fixture/bin/launchctl" <<'EOS'
#!/bin/bash
exit "${STUB_LAUNCHCTL_EXIT:-1}"
EOS
cat > "$fixture/bin/pgrep" <<'EOS'
#!/bin/bash
exit 1
EOS
cat > "$fixture/bin/defaults" <<'EOS'
#!/bin/bash
exit 0
EOS
cat > "$fixture/bin/security" <<EOS
#!/bin/bash
printf '%s\n' "\$*" >> "$fixture/security-calls"
exit 0
EOS
# 伪造 LaunchServices 注册表：安装副本必须保留，开发/废纸篓副本必须注销。
# 用户 Applications 路径用夹具 HOME，才能验证实现里的 "$HOME"/Applications 排除规则。
cat > "$fixture/bin/lsregister" <<EOS
#!/bin/bash
if [[ "\$1" == "-dump" ]]; then
  cat <<DUMP
path:                       /Applications/Flowatt.app (0x44a4)
path:                       $fixture/home/Applications/Flowatt.app (0x44a5)
path:                       /private/tmp/flowatt-perf/FlowattPerf.app (0x1528)
path:                       $fixture/home/.Trash/Flowatt.app (0x42d4)
path:                       /Applications/Other.app (0x4500)
DUMP
elif [[ "\$1" == "-u" ]]; then
  printf '%s\n' "\$2" >> "$fixture/lsregister-unregistered"
fi
exit 0
EOS
chmod +x "$fixture/bin/"*

run_clean() {
  HOME="$fixture/home" PATH="$fixture/bin:$PATH" \
    FLOWATT_LSREGISTER="$fixture/bin/lsregister" "$fixture/script/clean.sh" "$@"
}

# 1. 助手已注册时必须拒绝，且不删任何文件。
echo junk > "$fixture/dist/junk"
if STUB_LAUNCHCTL_EXIT=0 run_clean >/dev/null 2>&1; then
  echo 'Expected refusal while the helper is registered' >&2
  exit 1
fi
[ -e "$fixture/dist/junk" ]

# 2. 默认清理开发残留，保留开发签名钥匙串，且不触碰签名钥匙串。
echo x > "$fixture/home/Library/Preferences/io.flowatt.app.plist"
echo x > "$fixture/home/Library/Preferences/FlowattTests.ABC.plist"
mkdir -p "$fixture/home/Library/Caches/flowatt-kc"
echo x > "$fixture/home/Library/Caches/flowatt-kc/entry"
echo keep > "$fixture/home/Library/Keychains/dev.keychain-db"
run_clean >/dev/null
[ ! -e "$fixture/dist" ]
[ ! -e "$fixture/home/Library/Preferences/io.flowatt.app.plist" ]
[ ! -e "$fixture/home/Library/Preferences/FlowattTests.ABC.plist" ]
[ ! -e "$fixture/home/Library/Caches/flowatt-kc" ]
[ -e "$fixture/home/Library/Keychains/dev.keychain-db" ]
[ ! -e "$fixture/security-calls" ]
# 只注销开发与废纸篓副本；/Applications 与非 Flowatt 应用保持注册。
grep -qx '/private/tmp/flowatt-perf/FlowattPerf.app' "$fixture/lsregister-unregistered"
grep -qx "$fixture/home/.Trash/Flowatt.app" "$fixture/lsregister-unregistered"
[ "$(wc -l < "$fixture/lsregister-unregistered" | tr -d ' ')" = 2 ]
! grep -q '/Applications/' "$fixture/lsregister-unregistered"

# 3. --all 才删除 App 一键签名钥匙串与密码条目。
run_clean --all >/dev/null
grep -q 'delete-keychain' "$fixture/security-calls"
grep -q 'delete-generic-password' "$fixture/security-calls"

echo 'Cleanup checks passed.'
