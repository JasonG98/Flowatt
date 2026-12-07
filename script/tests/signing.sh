#!/bin/bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
source script/signing.sh

first=0123456789ABCDEF0123456789ABCDEF01234567
second=ABCDEF0123456789ABCDEF0123456789ABCDEF01

# bash 3.2 exempts a bare `[[ ]]` from errexit, so bare assertions use `[ ]`.

# Real `security find-identity -p codesigning` output: untrusted identities appear under
# "Matching identities" and again under "Valid identities only". The parser must read the
# first section only, so fixtures mirror that layout.
fixture() {
  printf 'Policy: Code Signing\n  Matching identities\n'
  printf '  %s\n' "$@"
  printf '     %d identities found\n\n  Valid identities only\n' "$#"
  printf '  %s\n' "$@"
  printf '     %d identities found\n' "$#"
}

flowatt_parse_identities "$(fixture)"
flowatt_select_identity - 0
[ "$FLOWATT_RESOLVED_IDENTITY" = - ]
if flowatt_select_identity - 1 >/dev/null 2>&1; then echo 'Expected missing-certificate rejection' >&2; exit 1; fi

flowatt_parse_identities "$(fixture "1) $first \"$FLOWATT_SIGNING_IDENTITY_NAME\" (CSSMERR_TP_NOT_TRUSTED)")"
flowatt_select_identity - 1
[ "$FLOWATT_RESOLVED_IDENTITY" = "$first" ]
flowatt_select_identity - 0
[ "$FLOWATT_RESOLVED_IDENTITY" = - ]
flowatt_select_identity "$FLOWATT_SIGNING_IDENTITY_NAME" 1
[ "$FLOWATT_RESOLVED_IDENTITY" = "$first" ]
flowatt_select_identity "$(printf '%s' "$first" | tr '[:upper:]' '[:lower:]')" 1
[ "$FLOWATT_RESOLVED_IDENTITY" = "$first" ]
if flowatt_select_identity 'not a certificate' 0 >/dev/null 2>&1; then echo 'Expected invalid-identity rejection' >&2; exit 1; fi

flowatt_parse_identities "$(fixture \
  "1) $first \"Apple Development: Example (TEAM)\"" \
  "2) $second \"Developer ID Application: Example (TEAM)\"")"
if flowatt_select_identity - 1 >/dev/null 2>&1; then echo 'Expected no automatic selection of non-local identities' >&2; exit 1; fi
flowatt_select_identity "$second" 1
[ "$FLOWATT_RESOLVED_IDENTITY" = "$second" ]

flowatt_parse_identities "$(fixture \
  "1) $first \"$FLOWATT_SIGNING_IDENTITY_NAME\"" \
  "2) $second \"Apple Distribution: Example (TEAM)\"")"
flowatt_select_identity - 1
[ "$FLOWATT_RESOLVED_IDENTITY" = "$first" ]
if flowatt_select_identity 'Local Code Signing' 1 >/dev/null 2>&1; then echo 'Expected unknown-identity rejection' >&2; exit 1; fi
[ -z "$FLOWATT_RESOLVED_IDENTITY" ]

# Two copies of the local identity are ambiguous and must not auto-select.
flowatt_parse_identities "$(fixture \
  "1) $first \"$FLOWATT_SIGNING_IDENTITY_NAME\"" \
  "2) $second \"$FLOWATT_SIGNING_IDENTITY_NAME\"")"
if flowatt_select_identity - 1 >/dev/null 2>&1; then echo 'Expected ambiguous-local-identity rejection' >&2; exit 1; fi
echo 'Signing selection checks passed (12 cases; fixture identities only).'

fixture_directory="$(mktemp -d)"
trap 'rm -rf "$fixture_directory"' EXIT
cd "$fixture_directory"
unset FLOWATT_SIGN_IDENTITY FLOWATT_REPOSITORY_URL FLOWATT_UNKNOWN_SETTING
cat > build-settings.env <<'FIXTURE'
FLOWATT_SIGN_IDENTITY="Flowatt Local Signing $(touch substitution-ran)"  # literal value
FLOWATT_REPOSITORY_URL='https://example.invalid/local#about'

  # FLOWATT_SIGN_IDENTITY=commented-out
FLOWATT_UNKNOWN_SETTING=ignored
touch command-ran
FIXTURE
fixture_identity='Flowatt Local Signing $(touch substitution-ran)'
fixture_repository_url='https://example.invalid/local#about'
flowatt_load_local_env build-settings.env
[ "$FLOWATT_SIGN_IDENTITY" = "$fixture_identity" ]
[ "$FLOWATT_REPOSITORY_URL" = "$fixture_repository_url" ]
[ -z "${FLOWATT_UNKNOWN_SETTING+x}" ]
[ ! -e substitution-ran ]
[ ! -e command-ran ]

export FLOWATT_SIGN_IDENTITY='Environment identity'
unset FLOWATT_REPOSITORY_URL
flowatt_load_local_env build-settings.env
[ "$FLOWATT_SIGN_IDENTITY" = 'Environment identity' ]
[ "$FLOWATT_REPOSITORY_URL" = "$fixture_repository_url" ]

unset FLOWATT_SIGN_IDENTITY
export FLOWATT_REPOSITORY_URL='https://example.invalid/environment'
flowatt_load_local_env build-settings.env
[ "$FLOWATT_SIGN_IDENTITY" = "$fixture_identity" ]
[ "$FLOWATT_REPOSITORY_URL" = 'https://example.invalid/environment' ]

export FLOWATT_SIGN_IDENTITY='' FLOWATT_REPOSITORY_URL=''
flowatt_load_local_env build-settings.env
[ -z "$FLOWATT_SIGN_IDENTITY" ]
[ -z "$FLOWATT_REPOSITORY_URL" ]

unset FLOWATT_SIGN_IDENTITY FLOWATT_REPOSITORY_URL
printf '%s' 'FLOWATT_REPOSITORY_URL= https://example.invalid/?a=b#about  # local link' > build-settings.env
flowatt_load_local_env build-settings.env
[ "$FLOWATT_REPOSITORY_URL" = 'https://example.invalid/?a=b#about' ]

# Keychain settings come from Local.env or the environment, never from the repository.
unset FLOWATT_SIGNING_KEYCHAIN FLOWATT_SIGNING_KEYCHAIN_PASSWORD
printf '%s\n' \
  "FLOWATT_SIGNING_KEYCHAIN=\"\$HOME/Library/Keychains/fixture.keychain-db\"" \
  "FLOWATT_SIGNING_KEYCHAIN_PASSWORD='fixture password'" > build-settings.env
flowatt_load_local_env build-settings.env
[ "$FLOWATT_SIGNING_KEYCHAIN" = "$HOME/Library/Keychains/fixture.keychain-db" ]
[ "$FLOWATT_SIGNING_KEYCHAIN_PASSWORD" = 'fixture password' ]
flowatt_require_signing_keychain
export FLOWATT_SIGNING_KEYCHAIN_PASSWORD='environment password'
flowatt_load_local_env build-settings.env
[ "$FLOWATT_SIGNING_KEYCHAIN_PASSWORD" = 'environment password' ]
unset FLOWATT_SIGNING_KEYCHAIN FLOWATT_SIGNING_KEYCHAIN_PASSWORD
if flowatt_require_signing_keychain >/dev/null 2>&1; then echo 'Expected missing-keychain rejection' >&2; exit 1; fi
echo 'Local configuration parsing and environment precedence checks passed.'
