#!/bin/sh
set +x
set -eu

script_directory=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

# Every workflow must use the Xcode pinned in .xcode-version, the same one
# scripts/verify-ios requires locally. A newer Xcode can resolve packages
# differently and fail on Package.resolved before any test runs.
version_file="$script_directory/../../.xcode-version"
[ -f "$version_file" ] || { printf '%s\n' 'Missing .xcode-version at the repository root' >&2; exit 1; }
required=$(tr -d '[:space:]' < "$version_file")
actual=$(xcodebuild -version 2>/dev/null | sed -n '1s/^Xcode //p')
if [ "$actual" != "$required" ]; then
    printf 'This workflow uses Xcode %s, but .xcode-version pins %s. Set the workflow Environment to Xcode %s.\n' \
        "${actual:-unknown}" "$required" "$required" >&2
    exit 1
fi

# This hook runs for a specific xcodebuild invocation, unlike post-clone.
# Test actions don't need credentials or generated app configuration.
case "${CI_XCODEBUILD_ACTION:-}" in
    build-for-testing|test-without-building)
        if [ -n "${SUPABASE_URL:-}${SUPABASE_PUBLISHABLE_KEY:-}${API_BASE_URL:-}${LOCAL_API_BASE_URL:-}${LOCAL_SUPABASE_URL:-}${LOCAL_SUPABASE_PUBLISHABLE_KEY:-}" ]; then
            printf '%s\n' 'Remove app service configuration from the Xcode Cloud Test workflow' >&2
            exit 1
        fi
        # Source is needed only in the first Test phase. Don't allow an
        # existing optional xcconfig to embed credentials in test products.
        if [ "$CI_XCODEBUILD_ACTION" = build-for-testing ]; then
            if [ -e "$script_directory/../Secrets.xcconfig" ] || [ -e "$script_directory/../Local.xcconfig" ]; then
                printf '%s\n' 'Use a clean checkout without Secrets.xcconfig or Local.xcconfig for Xcode Cloud Test' >&2
                exit 1
            fi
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

config_path="$script_directory/../Secrets.xcconfig"

umask 077
{
    printf 'SUPABASE_URL = %s\n' "$(escape_xcconfig_url "$SUPABASE_URL")"
    printf 'SUPABASE_PUBLISHABLE_KEY = %s\n' "$SUPABASE_PUBLISHABLE_KEY"
    printf 'API_BASE_URL = %s\n' "$(escape_xcconfig_url "$API_BASE_URL")"
} > "$config_path"
