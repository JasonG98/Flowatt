#!/bin/bash
# 清理本地开发残留：构建产物、App 偏好、测试残留与签名缓存。
# 不注销已注册的助手，不动系统数据库，也不删除 Config/Local.env 引用的开发签名钥匙串。
set -euo pipefail

FLOWATT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLOWATT_ALL=0
for argument in "$@"; do
  case "$argument" in
    --all) FLOWATT_ALL=1 ;;
    *)
      echo "用法：$0 [--all]" >&2
      echo "--all 同时删除 App 内一键签名创建的钥匙串与密码条目。" >&2
      exit 2
      ;;
  esac
done

# 已注册的助手只能由注册它的 App 干净注销；这里绝不改动系统注册。
if launchctl print system/io.flowatt.helper >/dev/null 2>&1; then
  cat >&2 <<'EOS'
检测到风扇助手仍注册在系统中，已停止清理。
请先打开注册它的 Flowatt，在“设置 → 功率与风扇”点击“移除风扇控制助手”，
退出 App 后再运行本脚本。若 App 已删除，按 README“移除”章节以管理员权限注销。
EOS
  exit 1
fi

if pgrep -x Flowatt >/dev/null 2>&1; then
  echo "Flowatt 正在运行，请先退出后再清理。" >&2
  exit 1
fi

# Launchpad 按 bundle ID 聚合图标；开发副本与已删除的构建会留下失效注册，导致占位图标。
# 只注销 /Applications 与 ~/Applications 以外的路径，安装副本保持注册。
flowatt_unregister_dev_copies() {
  local lsregister="${FLOWATT_LSREGISTER:-/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister}"
  [[ -x "$lsregister" ]] || return 0
  local path
  while IFS= read -r path; do
    case "$path" in
      /Applications/*|"$HOME"/Applications/*) continue ;;
    esac
    "$lsregister" -u "$path" >/dev/null 2>&1 || true
    echo "已注销失效注册：$path"
  done < <(
    "$lsregister" -dump 2>/dev/null \
      | sed -n 's/^[[:space:]]*path:[[:space:]]*\(.*\) (0x[0-9a-fA-F]*)$/\1/p' \
      | grep -i flowatt || true
  )
}

flowatt_unregister_dev_copies

rm -rf "$FLOWATT_ROOT/dist"
defaults delete io.flowatt.app >/dev/null 2>&1 || true
rm -f "$HOME"/Library/Preferences/io.flowatt.app.plist
rm -f "$HOME"/Library/Preferences/FlowattTests.*.plist
rm -rf "$HOME/Library/Caches/flowatt-kc"

if [[ "$FLOWATT_ALL" == 1 ]]; then
  security delete-keychain "$HOME/Library/Keychains/flowatt-signing.keychain-db" >/dev/null 2>&1 \
    || rm -f "$HOME/Library/Keychains/flowatt-signing.keychain-db"
  security delete-generic-password -s io.flowatt.signing >/dev/null 2>&1 || true
  echo "已删除 App 内一键签名创建的钥匙串与密码条目。"
fi

echo "已清理：dist/、App 偏好、测试残留、签名缓存、开发副本注册。"
echo "保留：Config/Local.env 及其引用的开发签名钥匙串。"
echo "复核：sfltool dumpbtm | grep -i flowatt 应无输出。"
