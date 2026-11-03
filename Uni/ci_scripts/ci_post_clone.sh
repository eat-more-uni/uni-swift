#!/bin/sh
set -eu

: "${SUPABASE_URL:?Set SUPABASE_URL in the Xcode Cloud workflow}"
: "${SUPABASE_PUBLISHABLE_KEY:?Set SUPABASE_PUBLISHABLE_KEY in the Xcode Cloud workflow}"
: "${API_BASE_URL:?Set API_BASE_URL in the Xcode Cloud workflow}"

escape_xcconfig_url() {
    printf '%s' "$1" | sed 's#://#:/$()/#'
}

script_directory=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
config_path="$script_directory/../Secrets.xcconfig"

umask 077
{
    printf 'SUPABASE_URL = %s\n' "$(escape_xcconfig_url "$SUPABASE_URL")"
    printf 'SUPABASE_PUBLISHABLE_KEY = %s\n' "$SUPABASE_PUBLISHABLE_KEY"
    printf 'API_BASE_URL = %s\n' "$(escape_xcconfig_url "$API_BASE_URL")"
} > "$config_path"
