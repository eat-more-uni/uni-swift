#!/bin/sh
set -eu

# The supervised simulator workflow must never fall through to production config.
if [ "${CI_WORKFLOW:-}" = "Uni PR Verification Tests" ] || [ "${CI_XCODE_SCHEME:-}" = "Uni PR Verification" ] || [ -n "${UNI_PR_FIXTURE:-}" ]; then
    [ "${UNI_PR_FIXTURE:-}" = "1" ] || { printf '%s\n' 'Set UNI_PR_FIXTURE=1 for PR verification' >&2; exit 1; }
    [ "${CI_WORKFLOW:-}" = "Uni PR Verification Tests" ] || { printf '%s\n' 'Fixture mode requires the manual PR verification workflow' >&2; exit 1; }
    [ "${CI_XCODE_SCHEME:-}" = "Uni PR Verification" ] || { printf '%s\n' 'Fixture mode requires the Uni PR Verification scheme' >&2; exit 1; }
    [ "${CI_START_CONDITION:-}" = "manual" ] || { printf '%s\n' 'Fixture verification requires an owner-started manual build' >&2; exit 1; }
    case "${CI_XCODEBUILD_ACTION:-}" in
        build-for-testing|test-without-building) ;;
        *) printf '%s\n' 'Fixture verification permits only test actions' >&2; exit 1 ;;
    esac
    for name in SUPABASE_URL SUPABASE_PUBLISHABLE_KEY API_BASE_URL LOCAL_API_BASE_URL LOCAL_SUPABASE_URL LOCAL_SUPABASE_PUBLISHABLE_KEY; do
        eval 'value=${'"$name"':-}'
        [ -z "$value" ] || { printf 'Remove %s from the fixture workflow\n' "$name" >&2; exit 1; }
    done
    script_directory=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
    umask 077
    {
        printf '%s\n' 'SUPABASE_URL = https:/$()/fixture.invalid'
        printf '%s\n' 'SUPABASE_PUBLISHABLE_KEY = synthetic-unused-key'
        printf '%s\n' 'API_BASE_URL = https:/$()/fixture.invalid'
        printf '%s\n' 'LOCAL_API_BASE_URL = https:/$()/fixture.invalid'
        printf '%s\n' 'LOCAL_SUPABASE_URL = https:/$()/fixture.invalid'
        printf '%s\n' 'LOCAL_SUPABASE_PUBLISHABLE_KEY = synthetic-unused-key'
        printf '%s\n' 'SWIFT_ACTIVE_COMPILATION_CONDITIONS = $(inherited) UNI_PR_FIXTURE'
    } > "$script_directory/../Secrets.xcconfig"
    exit 0
fi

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
