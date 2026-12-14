#!/bin/sh
set +x
set -eu

# This hook runs for a specific xcodebuild invocation, unlike post-clone.
# Test actions don't need credentials or generated app configuration.
case "${CI_XCODEBUILD_ACTION:-}" in
    build-for-testing|test-without-building)
        if [ -n "${SUPABASE_URL:-}${SUPABASE_PUBLISHABLE_KEY:-}${API_BASE_URL:-}${LOCAL_API_BASE_URL:-}${LOCAL_SUPABASE_URL:-}${LOCAL_SUPABASE_PUBLISHABLE_KEY:-}" ]; then
            printf '%s\n' 'Remove app service configuration from the Xcode Cloud Test workflow' >&2
            exit 1
        fi
        exit 0
        ;;
    archive|build|analyze) ;;
    *)
        printf '%s\n' 'Missing or unsupported CI_XCODEBUILD_ACTION; refusing to configure this build' >&2
        exit 1
        ;;
esac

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
