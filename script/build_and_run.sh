#!/bin/bash
set -euo pipefail

FLOWATT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$FLOWATT_ROOT/script/signing.sh"
FLOWATT_MODE=run
FLOWATT_MODE_SET=0
FLOWATT_REQUIRE_CERTIFICATE=0
FLOWATT_APP_ONLY=0
FLOWATT_CLI_IDENTITY=""
flowatt_usage() {
  echo "用法：$0 [--build-only|--verify|--release|--package|--check-signing] [--fan-control] [--app-only] [--sign-identity 名称或SHA-1]"
  echo "默认构建仅支持监控。--fan-control 使用本地自签名证书「${FLOWATT_SIGNING_IDENTITY_NAME}」。"
  echo "--check-signing 只检查本机签名身份，不构建、不退出应用、不安装助手。"
  echo "--app-only 仅更新现有已签名 App 的主程序，保留助手；仅用于 App 界面修改。"
  echo "--package 生成可发布的 ad-hoc 签名监控版并打包 dist/Flowatt.zip；需 FLOWATT_VERSION（如 0.1.0）。"
}
FLOWATT_VERSION=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    run|--build-only|--verify|--release|--package|--check-signing)
      if [[ "$FLOWATT_MODE_SET" == 1 ]]; then flowatt_usage >&2; exit 2; fi
      FLOWATT_MODE="$1"; FLOWATT_MODE_SET=1 ;;
    --fan-control) FLOWATT_REQUIRE_CERTIFICATE=1 ;;
    --app-only) FLOWATT_APP_ONLY=1; FLOWATT_REQUIRE_CERTIFICATE=1 ;;
    --version)
      if [[ $# -lt 2 || -z "$2" || "$2" == --* ]]; then flowatt_usage >&2; exit 2; fi
      FLOWATT_VERSION="$2"; shift ;;
    --sign-identity)
      if [[ $# -lt 2 || -z "$2" || "$2" == --* ]]; then flowatt_usage >&2; exit 2; fi
      FLOWATT_CLI_IDENTITY="$2"; shift ;;
    --help|-h) flowatt_usage; exit 0 ;;
    *) flowatt_usage >&2; exit 2 ;;
  esac
  shift
done
cd "$FLOWATT_ROOT"
if [[ -f Config/Local.env ]]; then flowatt_load_local_env Config/Local.env; fi
# Monitor and --package builds sign ad-hoc and carry no keychain; keep the variable defined so
# `codesign --keychain ""` is valid under `set -u`.
FLOWATT_SIGNING_KEYCHAIN="${FLOWATT_SIGNING_KEYCHAIN:-}"
FLOWATT_SIGN_IDENTITY="${FLOWATT_CLI_IDENTITY:-${FLOWATT_SIGN_IDENTITY:--}}"
if [[ "$FLOWATT_MODE" == --package ]]; then
  # The published build is monitor-only: ad-hoc signing, no fan control, no local keychain.
  if [[ "$FLOWATT_REQUIRE_CERTIFICATE" == 1 || "$FLOWATT_APP_ONLY" == 1 ]]; then
    echo "--package 只生成 ad-hoc 签名监控版，不能与 --fan-control / --app-only 同时使用。" >&2
    exit 2
  fi
  FLOWATT_SIGN_IDENTITY=-
  if [[ -z "$FLOWATT_VERSION" ]]; then
    echo "--package 需要版本号：--version 0.1.0（或设置 FLOWATT_VERSION）。" >&2
    exit 2
  fi
  if [[ ! "$FLOWATT_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "版本号必须为 主.次.修订（如 0.1.0）：$FLOWATT_VERSION" >&2
    exit 2
  fi
fi
if [[ "$FLOWATT_REQUIRE_CERTIFICATE" == 1 || "$FLOWATT_SIGN_IDENTITY" != - || "$FLOWATT_MODE" == --check-signing ]]; then
  flowatt_read_identities
fi
if [[ "$FLOWATT_MODE" == --check-signing ]]; then
  echo "检查风扇控制构建所需的本地签名身份："
  flowatt_select_identity "$FLOWATT_SIGN_IDENTITY" 1
  echo "可用签名身份：$FLOWATT_RESOLVED_IDENTITY"
  echo "下一步：./script/build_and_run.sh --fan-control --build-only"
  echo "签名后仍需在系统设置中批准助手，并验证本机风扇控制。"
  exit 0
fi
# Fail before stopping a working app or replacing its bundle if signing is not ready.
flowatt_select_identity "$FLOWATT_SIGN_IDENTITY" "$FLOWATT_REQUIRE_CERTIFICATE"
FLOWATT_SIGN_IDENTITY="$FLOWATT_RESOLVED_IDENTITY"
if [[ "$FLOWATT_SIGN_IDENTITY" == - ]]; then
  echo "构建模式：仅监控（临时签名）。启用风扇控制构建请加 --fan-control。"
else
  flowatt_require_signing_keychain
  echo "使用签名身份：$FLOWATT_SIGN_IDENTITY"
  security unlock-keychain -p "$FLOWATT_SIGNING_KEYCHAIN_PASSWORD" "$FLOWATT_SIGNING_KEYCHAIN"
fi
FLOWATT_CONFIGURATION=debug
if [[ "$FLOWATT_MODE" == --release || "$FLOWATT_MODE" == --package ]]; then FLOWATT_CONFIGURATION=release; fi
FLOWATT_APP="$FLOWATT_ROOT/dist/Flowatt.app"
# Packaging must never overwrite the local dev build: the two differ in signing identity,
# and replacing an app that has a registered helper breaks that registration.
if [[ "$FLOWATT_MODE" == --package ]]; then
  FLOWATT_APP="$FLOWATT_ROOT/dist/release/Flowatt.app"
fi

if [[ "$FLOWATT_APP_ONLY" == 1 ]]; then
  # Never switch identity underneath an already authorized helper.
  codesign --verify --deep --strict -R "=identifier io.flowatt.app and certificate leaf = H\"$FLOWATT_SIGN_IDENTITY\"" "$FLOWATT_APP"
  codesign --verify --strict -R "=identifier io.flowatt.helper and certificate leaf = H\"$FLOWATT_SIGN_IDENTITY\"" "$FLOWATT_APP/Contents/Library/HelperTools/FlowattHelper"
elif [[ "$FLOWATT_MODE" == --package ]]; then
  # Packaging runs on a clean CI machine; never touch a locally registered helper or running app.
  :
elif launchctl print system/io.flowatt.helper >/dev/null 2>&1; then
  echo "检测到已注册的风扇助手，完整重建已停止。请打开注册它的 Flowatt，在“设置 → 功率与风扇”点击“移除风扇控制助手”。移除成功后退出 App，再重试构建。" >&2
  echo "若无法连接助手，请检查原签名 App 是否仍在注册位置，并在“系统设置 → 通用 → 登录项与扩展”检查后台权限。仅修改 App 界面可用 --app-only。" >&2
  exit 1
fi

# Only stop this workspace's process, not a separate installed copy.
if [[ "$FLOWATT_MODE" != --package ]]; then
for FLOWATT_PID in $(pgrep -x Flowatt || true); do
    if [[ "$(ps -p "$FLOWATT_PID" -o comm=)" == "$FLOWATT_APP/Contents/MacOS/Flowatt" ]]; then
      kill -TERM "$FLOWATT_PID"
      for ((FLOWATT_WAIT=0; FLOWATT_WAIT<40; FLOWATT_WAIT++)); do
        kill -0 "$FLOWATT_PID" 2>/dev/null || break
        sleep 0.1
      done
      if kill -0 "$FLOWATT_PID" 2>/dev/null; then
        echo "Existing Flowatt is still exiting; build stopped to preserve its bundle." >&2; exit 1
      fi
    fi
done
fi

if [[ "$FLOWATT_APP_ONLY" == 1 ]]; then
  swift build -c "$FLOWATT_CONFIGURATION" --arch arm64 --product Flowatt
else
  swift build -c "$FLOWATT_CONFIGURATION" --arch arm64
fi
FLOWATT_BIN="$(swift build -c "$FLOWATT_CONFIGURATION" --arch arm64 --show-bin-path)"
FLOWATT_STAGE="$(dirname "$FLOWATT_APP")/Flowatt-staging.app"
mkdir -p "$(dirname "$FLOWATT_APP")"
rm -rf "$FLOWATT_STAGE"
if [[ "$FLOWATT_APP_ONLY" == 1 ]]; then
  FLOWATT_BACKUP="$(mktemp -d "$FLOWATT_ROOT/dist/.app-update.XXXXXX")"
  trap 'rm -rf "$FLOWATT_BACKUP" "$FLOWATT_STAGE"' EXIT
  ditto "$FLOWATT_APP" "$FLOWATT_STAGE"
  cp "$FLOWATT_BIN/Flowatt" "$FLOWATT_STAGE/Contents/MacOS/Flowatt"
  if [[ "$FLOWATT_CONFIGURATION" == release ]]; then
    strip -x "$FLOWATT_STAGE/Contents/MacOS/Flowatt"
  fi
else
  mkdir -p "$FLOWATT_STAGE/Contents/MacOS" "$FLOWATT_STAGE/Contents/Resources" \
    "$FLOWATT_STAGE/Contents/Library/HelperTools" "$FLOWATT_STAGE/Contents/Library/LaunchDaemons"
  cp "$FLOWATT_BIN/Flowatt" "$FLOWATT_STAGE/Contents/MacOS/Flowatt"
  cp "$FLOWATT_BIN/FlowattHelper" "$FLOWATT_STAGE/Contents/Library/HelperTools/FlowattHelper"
  cp Config/Info.plist "$FLOWATT_STAGE/Contents/Info.plist"
  cp Config/io.flowatt.helper.plist "$FLOWATT_STAGE/Contents/Library/LaunchDaemons/"
  cp LICENSE THIRD_PARTY_NOTICES.md "$FLOWATT_STAGE/Contents/Resources/"
  cp script/local_sign_app.sh "$FLOWATT_STAGE/Contents/Resources/local_sign_app.sh"
  if [[ -f assets/Flowatt.icns ]]; then cp assets/Flowatt.icns "$FLOWATT_STAGE/Contents/Resources/"; fi
  if [[ "$FLOWATT_MODE" == --package ]]; then
    /usr/bin/plutil -replace CFBundleShortVersionString -string "$FLOWATT_VERSION" "$FLOWATT_STAGE/Contents/Info.plist"
    FLOWATT_BUILD_NUMBER="$(git -C "$FLOWATT_ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"
    /usr/bin/plutil -replace CFBundleVersion -string "$FLOWATT_BUILD_NUMBER" "$FLOWATT_STAGE/Contents/Info.plist"
  fi
  if [[ -n "${FLOWATT_REPOSITORY_URL:-}" ]]; then
    /usr/bin/plutil -insert FlowattRepositoryURL -string "$FLOWATT_REPOSITORY_URL" "$FLOWATT_STAGE/Contents/Info.plist"
  fi
  if [[ "$FLOWATT_CONFIGURATION" == release ]]; then
    strip -x "$FLOWATT_STAGE/Contents/MacOS/Flowatt" "$FLOWATT_STAGE/Contents/Library/HelperTools/FlowattHelper"
  fi
  codesign --force --options runtime --keychain "$FLOWATT_SIGNING_KEYCHAIN" --sign "$FLOWATT_SIGN_IDENTITY" --identifier io.flowatt.helper "$FLOWATT_STAGE/Contents/Library/HelperTools/FlowattHelper"
fi
codesign --force --options runtime --keychain "$FLOWATT_SIGNING_KEYCHAIN" --sign "$FLOWATT_SIGN_IDENTITY" --identifier io.flowatt.app "$FLOWATT_STAGE"
codesign --verify --deep --strict "$FLOWATT_STAGE"
if [[ "$FLOWATT_APP_ONLY" == 1 ]]; then
  diff -rq "$FLOWATT_APP/Contents/Library" "$FLOWATT_STAGE/Contents/Library"
  # Keep the registered bundle directory and helper inode intact. Roll back both
  # changed files if the resulting bundle fails verification or the update exits early.
  cp -p "$FLOWATT_APP/Contents/MacOS/Flowatt" "$FLOWATT_BACKUP/Flowatt"
  cp -p "$FLOWATT_APP/Contents/_CodeSignature/CodeResources" "$FLOWATT_BACKUP/CodeResources"
  flowatt_rollback_app() {
    cp -p "$FLOWATT_BACKUP/Flowatt" "$FLOWATT_APP/Contents/MacOS/Flowatt"
    cp -p "$FLOWATT_BACKUP/CodeResources" "$FLOWATT_APP/Contents/_CodeSignature/CodeResources"
    rm -rf "$FLOWATT_BACKUP" "$FLOWATT_STAGE"
  }
  trap flowatt_rollback_app EXIT
  mv -f "$FLOWATT_STAGE/Contents/MacOS/Flowatt" "$FLOWATT_APP/Contents/MacOS/Flowatt"
  mv -f "$FLOWATT_STAGE/Contents/_CodeSignature/CodeResources" "$FLOWATT_APP/Contents/_CodeSignature/CodeResources"
  codesign --verify --deep --strict "$FLOWATT_APP"
  trap - EXIT
  rm -rf "$FLOWATT_BACKUP" "$FLOWATT_STAGE"
  echo "已更新主程序，保留现有助手及其路径。"
else
  rm -rf "$FLOWATT_APP"
  mv "$FLOWATT_STAGE" "$FLOWATT_APP"
fi
echo "Built $FLOWATT_APP"
if [[ "$FLOWATT_MODE" == --package ]]; then
  FLOWATT_ZIP="$(dirname "$FLOWATT_APP")/Flowatt-$FLOWATT_VERSION.zip"
  rm -f "$FLOWATT_ZIP"
  ditto -c -k --norsrc --keepParent "$FLOWATT_APP" "$FLOWATT_ZIP"
  echo "Packaged $FLOWATT_ZIP"
  shasum -a 256 "$FLOWATT_ZIP"
  exit 0
fi
if [[ "$FLOWATT_SIGN_IDENTITY" != - && "$FLOWATT_APP_ONLY" != 1 ]]; then
  echo "已完成本地自签名。请将应用保留在固定位置，在 App 中开启风扇，并在“系统设置 → 通用 → 登录项与扩展”批准后台助手。"
fi
if [[ "$FLOWATT_MODE" == --build-only || "$FLOWATT_MODE" == --release ]]; then exit 0; fi
/usr/bin/open "$FLOWATT_APP"
if [[ "$FLOWATT_MODE" == --verify ]]; then
  for ((FLOWATT_WAIT=0; FLOWATT_WAIT<20; FLOWATT_WAIT++)); do
    for FLOWATT_PID in $(pgrep -x Flowatt || true); do
      if [[ "$(ps -p "$FLOWATT_PID" -o comm=)" == "$FLOWATT_APP/Contents/MacOS/Flowatt" ]]; then
        for ((FLOWATT_CHECK=0; FLOWATT_CHECK<4; FLOWATT_CHECK++)); do
          sleep 0.25
          if ! kill -0 "$FLOWATT_PID" 2>/dev/null; then
            echo "Flowatt exited during startup (pid $FLOWATT_PID)" >&2; exit 1
          fi
        done
        echo "Flowatt stayed running for one second (pid $FLOWATT_PID)"; exit 0
      fi
    done
    sleep 0.25
  done
  echo "Flowatt did not stay running" >&2; exit 1
fi
