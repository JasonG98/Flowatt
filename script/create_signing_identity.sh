#!/bin/bash
# Create the persistent self-signed code-signing identity used for local fan control.
# Idempotent: exits without changes if the identity already exists. Never uses sudo and
# never changes certificate trust settings, so the App can only be run on this Mac.
set -euo pipefail

FLOWATT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$FLOWATT_ROOT/script/signing.sh"
if [[ -f "$FLOWATT_ROOT/Config/Local.env" ]]; then flowatt_load_local_env "$FLOWATT_ROOT/Config/Local.env"; fi
# Fail before touching anything when the keychain path is unset (fresh machine, no local config).
flowatt_require_signing_keychain

identity_exists() {
  flowatt_read_identities 2>/dev/null || return 1
  local index
  for ((index=0; index<${#FLOWATT_IDENTITY_NAMES[@]}; index++)); do
    if [[ "${FLOWATT_IDENTITY_NAMES[index]}" == "$FLOWATT_SIGNING_IDENTITY_NAME" ]]; then return 0; fi
  done
  return 1
}

if [[ -f "$FLOWATT_SIGNING_KEYCHAIN" ]] && identity_exists; then
  echo "签名身份已存在：$FLOWATT_SIGNING_IDENTITY_NAME"
  echo "钥匙串：$FLOWATT_SIGNING_KEYCHAIN"
  exit 0
fi

if [[ -e "$FLOWATT_SIGNING_KEYCHAIN" ]]; then
  echo "钥匙串已存在但缺少签名身份：$FLOWATT_SIGNING_KEYCHAIN" >&2
  echo "请先确认其内容，或删除后重新运行本脚本。" >&2
  exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# ponytail: one 10-year self-signed cert; rotate by deleting the keychain and re-running.
/usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
  -keyout "$work/key.pem" -out "$work/cert.pem" \
  -subj "/CN=$FLOWATT_SIGNING_IDENTITY_NAME" \
  -addext "basicConstraints=critical,CA:false" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" >/dev/null 2>&1

/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
  -name "$FLOWATT_SIGNING_IDENTITY_NAME" -out "$work/identity.p12" \
  -passout "pass:$FLOWATT_SIGNING_KEYCHAIN_PASSWORD" >/dev/null 2>&1

security create-keychain -p "$FLOWATT_SIGNING_KEYCHAIN_PASSWORD" "$FLOWATT_SIGNING_KEYCHAIN"
security set-keychain-settings "$FLOWATT_SIGNING_KEYCHAIN"
security unlock-keychain -p "$FLOWATT_SIGNING_KEYCHAIN_PASSWORD" "$FLOWATT_SIGNING_KEYCHAIN"
security import "$work/identity.p12" -k "$FLOWATT_SIGNING_KEYCHAIN" \
  -P "$FLOWATT_SIGNING_KEYCHAIN_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: \
  -s -k "$FLOWATT_SIGNING_KEYCHAIN_PASSWORD" "$FLOWATT_SIGNING_KEYCHAIN" >/dev/null

if ! identity_exists; then
  echo "创建签名身份失败：$FLOWATT_SIGNING_IDENTITY_NAME" >&2
  exit 1
fi

echo "已创建签名身份：$FLOWATT_SIGNING_IDENTITY_NAME"
echo "钥匙串：$FLOWATT_SIGNING_KEYCHAIN"
echo "证书未加入系统信任，仅用于本机构建。下一步：./script/build_and_run.sh --fan-control --build-only"
