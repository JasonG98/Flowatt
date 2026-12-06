#!/bin/bash
# Shared by the build entry point and fixture tests. Does not change any keychain or config.

flowatt_load_local_env() {
  local assignment='^[[:space:]]*(FLOWATT_SIGN_IDENTITY|FLOWATT_REPOSITORY_URL)[[:space:]]*=(.*)$'
  local single_quoted="^[[:space:]]*'([^']*)'[[:space:]]*(#.*)?$"
  local double_quoted='^[[:space:]]*"([^"]*)"[[:space:]]*(#.*)?$'
  local line key value file_identity='' file_repository_url=''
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
    esac
  done < "$1"
  # An explicitly empty environment value also overrides the file.
  FLOWATT_SIGN_IDENTITY="${FLOWATT_SIGN_IDENTITY-$file_identity}"
  FLOWATT_REPOSITORY_URL="${FLOWATT_REPOSITORY_URL-$file_repository_url}"
}

flowatt_read_identities() {
  local output
  if ! output="$(security find-identity -v -p codesigning 2>&1)"; then
    echo "无法读取签名身份：$output" >&2
    return 1
  fi
  flowatt_parse_identities "$output"
}

flowatt_parse_identities() {
  FLOWATT_IDENTITY_HASHES=()
  FLOWATT_IDENTITY_NAMES=()
  local hash name
  while IFS=$'\t' read -r hash name; do
    [[ -n "$hash" ]] || continue
    FLOWATT_IDENTITY_HASHES+=("$hash")
    FLOWATT_IDENTITY_NAMES+=("$name")
  done < <(printf '%s\n' "$1" | sed -nE 's/^[[:space:]]*[0-9]+\) ([[:xdigit:]]{40}) "(.*)"$/\1\	\2/p')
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
      # Auto-selection only uses Apple identities suitable for signing an application.
      case "$name" in
        "Apple Development: "*|"Developer ID Application: "*) ;;
        *) continue ;;
      esac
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
      echo "未找到可自动选择的 Apple Development 或 Developer ID Application 签名身份。" >&2
      echo "请在 Xcode → Settings → Apple Accounts → Manage Certificates 中创建 Apple Development 证书，然后重试。" >&2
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
