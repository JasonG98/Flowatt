#!/bin/bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
source script/signing.sh

first=0123456789ABCDEF0123456789ABCDEF01234567
second=ABCDEF0123456789ABCDEF0123456789ABCDEF01
flowatt_parse_identities '     0 valid identities found'
flowatt_select_identity - 0
[[ "$FLOWATT_RESOLVED_IDENTITY" == - ]]
if flowatt_select_identity - 1 >/dev/null 2>&1; then echo 'Expected missing-certificate rejection' >&2; exit 1; fi

flowatt_parse_identities "  1) $first \"Apple Development: Example (TEAM)\"
     1 valid identities found"
flowatt_select_identity - 1
[[ "$FLOWATT_RESOLVED_IDENTITY" == "$first" ]]
flowatt_select_identity - 0
[[ "$FLOWATT_RESOLVED_IDENTITY" == - ]]
flowatt_select_identity 'Apple Development: Example (TEAM)' 1
[[ "$FLOWATT_RESOLVED_IDENTITY" == "$first" ]]
flowatt_select_identity "$(printf '%s' "$first" | tr '[:upper:]' '[:lower:]')" 1
[[ "$FLOWATT_RESOLVED_IDENTITY" == "$first" ]]
if flowatt_select_identity 'not a certificate' 0 >/dev/null 2>&1; then echo 'Expected invalid-identity rejection' >&2; exit 1; fi

flowatt_parse_identities "  1) $first \"Apple Development: Example (TEAM)\"
  2) $second \"Developer ID Application: Example (TEAM)\"
     2 valid identities found"
if flowatt_select_identity - 1 >/dev/null 2>&1; then echo 'Expected ambiguous-identity rejection' >&2; exit 1; fi
flowatt_select_identity "$second" 1
[[ "$FLOWATT_RESOLVED_IDENTITY" == "$second" ]]

flowatt_parse_identities "  1) $first \"Local Code Signing\"
  2) $second \"Apple Distribution: Example (TEAM)\""
if flowatt_select_identity - 1 >/dev/null 2>&1; then echo 'Expected no automatic selection of other identities' >&2; exit 1; fi
flowatt_select_identity 'Local Code Signing' 1
[[ "$FLOWATT_RESOLVED_IDENTITY" == "$first" ]]
echo 'Signing selection checks passed (11 cases; fixture identities only).'
