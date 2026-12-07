#!/bin/bash
# Sign an installed Flowatt.app with a local self-signed identity so the privileged fan helper
# can be registered. Runs on the user's machine after a Homebrew install; the private key never
# leaves it. Idempotent: reuses an existing identity and keychain.
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "用法：$0 /path/to/Flowatt.app" >&2
  exit 2
fi
APP="$1"
IDENTITY="Flowatt Local Signing"
KEYCHAIN="$HOME/Library/Keychains/flowatt-signing.keychain-db"
SERVICE="io.flowatt.signing"

[[ -d "$APP" ]] || { echo "找不到应用：$APP" >&2; exit 1; }
[[ -w "$APP" ]] || { echo "应用目录不可写：$APP（请安装到用户可写的位置）" >&2; exit 1; }

# One random keychain password, stored in the login keychain so later runs reuse it.
password="$(/usr/bin/security find-generic-password -a "$USER" -s "$SERVICE" -w 2>/dev/null || true)"
if [[ -z "$password" ]]; then
  password="$(/usr/bin/openssl rand -hex 32)"
  /usr/bin/security add-generic-password -U -a "$USER" -s "$SERVICE" -w "$password"
fi

if [[ -f "$KEYCHAIN" ]]; then
  /usr/bin/security unlock-keychain -p "$password" "$KEYCHAIN"
else
  /usr/bin/security create-keychain -p "$password" "$KEYCHAIN"
  /usr/bin/security set-keychain-settings "$KEYCHAIN"
  /usr/bin/security unlock-keychain -p "$password" "$KEYCHAIN"
fi

if ! /usr/bin/security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$IDENTITY\""; then
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  # All three extensions are required: with only codeSigning, codesign reports "no identity found".
  /usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
    -keyout "$work/key.pem" -out "$work/cert.pem" \
    -subj "/CN=$IDENTITY" \
    -addext "basicConstraints=critical,CA:false" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" >/dev/null 2>&1
  /usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
    -name "$IDENTITY" -out "$work/identity.p12" -passout "pass:$password" >/dev/null 2>&1
  /usr/bin/security import "$work/identity.p12" -k "$KEYCHAIN" -P "$password" \
    -T /usr/bin/codesign >/dev/null
  /usr/bin/security set-key-partition-list -S apple-tool:,apple:,codesign: \
    -s -k "$password" "$KEYCHAIN" >/dev/null
fi

# Sign the nested helper first so the outer bundle seals its new hash.
/usr/bin/codesign --force --options runtime --keychain "$KEYCHAIN" \
  --sign "$IDENTITY" --identifier io.flowatt.helper \
  "$APP/Contents/Library/HelperTools/FlowattHelper"
/usr/bin/codesign --force --options runtime --keychain "$KEYCHAIN" \
  --sign "$IDENTITY" --identifier io.flowatt.app "$APP"
/usr/bin/codesign --verify --deep --strict "$APP"
echo "已使用本地自签名证书签名：$APP"
