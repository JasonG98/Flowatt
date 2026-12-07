#!/bin/bash
# Shared by the build entry point and fixture tests. Does not change any keychain or config.

# The local, self-signed identity created by script/create_signing_identity.sh.
# The keychain path and password live in Config/Local.env (gitignored) or the environment,
# never in the repository. Entry points call flowatt_require_signing_keychain after
# loading Local.env.
FLOWATT_SIGNING_IDENTITY_NAME='Flowatt Local Signing'

flowatt_require_signing_keychain() {
  local missing=""
  [[ -n "${FLOWATT_SIGNING_KEYCHAIN:-}" ]] || missing="$missing FLOWATT_SIGNING_KEYCHAIN"
  [[ -n "${FLOWATT_SIGNING_KEYCHAIN_PASSWORD:-}" ]] || missing="$missing FLOWATT_SIGNING_KEYCHAIN_PASSWORD"
  if [[ -n "$missing" ]]; then
    echo "缺少本地钥匙串配置：$missing" >&2
    echo "在 Config/Local.env 中设置（已被 git 忽略），或先运行 ./script/create_signing_identity.sh。" >&2
    return 1
  fi
}

flowatt_load_local_env() {
  local assignment='^[[:space:]]*(FLOWATT_SIGN_IDENTITY|FLOWATT_REPOSITORY_URL|FLOWATT_SIGNING_KEYCHAIN|FLOWATT_SIGNING_KEYCHAIN_PASSWORD)[[:space:]]*=(.*)$'
  local single_quoted="^[[:space:]]*'([^']*)'[[:space:]]*(#.*)?$"
  local double_quoted='^[[:space:]]*"([^"]*)"[[:space:]]*(#.*)?$'
  local line key value file_identity='' file_repository_url='' file_keychain='' file_password=''
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ $line =~ $assignment ]] || continue
    key="${BASH_REMATCH[1]}"
    value="${BASH_REMATCH[2]}"
    if [[ $value =~ $single_quoted || $value =~ $double_quoted ]]; then
      value="${BASH_REMATCH[1]}"
    else
      value="${value%%[[:space:]]#*}"
      value="${value#"${value%%[![:space:]]*}"}"
      value="${value%"${value##*[![:space:]]}"}"
    fi
    case "$key" in
      FLOWATT_SIGN_IDENTITY) file_identity="$value" ;;
      FLOWATT_REPOSITORY_URL) file_repository_url="$value" ;;
      FLOWATT_SIGNING_KEYCHAIN)
        # The example file uses $HOME/~; expand the prefix literally (no eval).
        value="${value/#\~/$HOME}"
        value="${value/#\$HOME/$HOME}"
        file_keychain="$value" ;;
      FLOWATT_SIGNING_KEYCHAIN_PASSWORD) file_password="$value" ;;
    esac
  done < "$1"
  # An explicitly empty environment value also overrides the file.
  FLOWATT_SIGN_IDENTITY="${FLOWATT_SIGN_IDENTITY-$file_identity}"
  FLOWATT_REPOSITORY_URL="${FLOWATT_REPOSITORY_URL-$file_repository_url}"
  FLOWATT_SIGNING_KEYCHAIN="${FLOWATT_SIGNING_KEYCHAIN-$file_keychain}"
  FLOWATT_SIGNING_KEYCHAIN_PASSWORD="${FLOWATT_SIGNING_KEYCHAIN_PASSWORD-$file_password}"
}

flowatt_read_identities() {
  local output
  if ! output="$(security find-identity -p codesigning "${FLOWATT_SIGNING_KEYCHAIN:-}" 2>&1)"; then
    echo "无法读取签名身份：$output" >&2
    return 1
  fi
  flowatt_parse_identities "$output"
}

# Untrusted self-signed identities are listed under "Matching identities" and again
# under "Valid identities only"; parse only the first section to avoid duplicates.
flowatt_parse_identities() {
  FLOWATT_IDENTITY_HASHES=()
  FLOWATT_IDENTITY_NAMES=()
  local hash name
  while IFS=$'\t' read -r hash name; do
    FLOWATT_IDENTITY_HASHES+=("$hash")
    FLOWATT_IDENTITY_NAMES+=("$name")
  done < <(
    printf '%s\n' "$1" \
      | sed -nE '/Matching identities/,/Valid identities only/ s/^[[:space:]]*[0-9]+\) ([[:xdigit:]]{40}) "(.*)"(.*)$/\1\t\2/p'
  )
}

flowatt_list_identities() {
  local index
  for ((index=0; index<${#FLOWATT_IDENTITY_HASHES[@]}; index++)); do
    printf '  %s  %s\n' "${FLOWATT_IDENTITY_HASHES[index]}" "${FLOWATT_IDENTITY_NAMES[index]}"
  done
}

flowatt_select_identity() {
  local requested="$1" require_certificate="$2" index matches=0 selected=""
  FLOWATT_RESOLVED_IDENTITY=""
  if [[ "$requested" == - && "$require_certificate" == 0 ]]; then
    FLOWATT_RESOLVED_IDENTITY=-
    return 0
  fi
  for ((index=0; index<${#FLOWATT_IDENTITY_HASHES[@]}; index++)); do
    local name="${FLOWATT_IDENTITY_NAMES[index]}" hash="${FLOWATT_IDENTITY_HASHES[index]}"
    if [[ "$requested" == - ]]; then
      [[ "$name" == "$FLOWATT_SIGNING_IDENTITY_NAME" ]] || continue
    elif [[ "$name" != "$requested" && "$hash" != "$(printf '%s' "$requested" | tr '[:lower:]' '[:upper:]')" ]]; then
      continue
    fi
    matches=$((matches + 1))
    selected="$hash"
  done
  if [[ "$matches" == 1 ]]; then
    FLOWATT_RESOLVED_IDENTITY="$selected"
    return 0
  fi
  if [[ "$matches" == 0 ]]; then
    if [[ "$requested" == - ]]; then
      echo "未找到本地签名证书「${FLOWATT_SIGNING_IDENTITY_NAME}」，钥匙串：${FLOWATT_SIGNING_KEYCHAIN:-未配置}" >&2
      echo "先运行 ./script/create_signing_identity.sh 创建，再重试。" >&2
    else
      echo "指定的签名身份不可用；请检查证书是否有效、私钥是否在本机钥匙串中。" >&2
    fi
  else
    echo "找到多个匹配的签名身份，请使用 --sign-identity 后跟下列某个 SHA-1 明确选择。" >&2
  fi
  flowatt_list_identities >&2
  echo "未开始构建，也未修改 Config/Local.env。" >&2
  return 1
}
