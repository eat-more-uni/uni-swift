#!/usr/bin/env bash
set -euo pipefail

: "${BASE:?Set BASE to the FastAPI base URL}"
: "${TOKEN:?Set TOKEN to a current Supabase access token}"

BASE=${BASE%/}
RECIPE_ID=""
DELETED=0
LAST_BODY=""

cleanup() {
  if [[ -z "$RECIPE_ID" || "$DELETED" == 1 ]]; then
    return
  fi

  for version in 4 3 2 1; do
    status=$(curl -sS -o /dev/null -w '%{http_code}' \
      -X DELETE "$BASE/v1/recipes/$RECIPE_ID" \
      -H "Authorization: Bearer $TOKEN" \
      -H "Content-Type: application/json" \
      -d "{\"expected_version\":$version}")
    if [[ "$status" == 200 ]]; then
      printf 'Cleanup deleted recipe %s.\n' "$RECIPE_ID"
      return
    fi
  done

  printf 'Cleanup could not confirm deletion of recipe %s.\n' "$RECIPE_ID" >&2
}
trap cleanup EXIT

request() {
  local label=$1
  local expected=$2
  shift 2

  local response status
  response=$(curl -sS -w $'\n%{http_code}' "$@")
  status=${response##*$'\n'}
  LAST_BODY=${response%$'\n'*}

  printf '\n%s\nHTTP %s\n%s\n' "$label" "$status" "$LAST_BODY"
  if [[ "$status" != "$expected" ]]; then
    printf 'Expected HTTP %s.\n' "$expected" >&2
    exit 1
  fi
}

request "1. Create draft" 200 \
  -X POST "$BASE/v1/recipes" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"","status":"draft","ingredients":[{"text":"Flour","quantity":"2","unit":"cups"},{"text":"Salt","quantity":"1","unit":"tsp"}],"instructions":[{"text":"Mix the ingredients"}]}'
RECIPE_ID=$(printf '%s' "$LAST_BODY" | python3 -c \
  'import json, sys; print(json.load(sys.stdin)["id"])')

request "2. Reject incomplete publish" 422 \
  -X PUT "$BASE/v1/recipes/$RECIPE_ID" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"","status":"published","expected_version":1,"ingredients":[{"text":"Flour","quantity":"2","unit":"cups"},{"text":"Salt","quantity":"1","unit":"tsp"}],"instructions":[{"text":"Mix the ingredients"}]}'

request "3. Publish complete recipe" 200 \
  -X PUT "$BASE/v1/recipes/$RECIPE_ID" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"Phase 6 biscuits","status":"published","expected_version":1,"ingredients":[{"text":"Flour","quantity":"2","unit":"cups"},{"text":"Salt","quantity":"1","unit":"tsp"}],"instructions":[{"text":"Mix the ingredients"}]}'

request "4. Reorder ingredients" 200 \
  -X PUT "$BASE/v1/recipes/$RECIPE_ID" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"Phase 6 biscuits","status":"published","expected_version":2,"ingredients":[{"text":"Salt","quantity":"1","unit":"tsp"},{"text":"Flour","quantity":"2","unit":"cups"}],"instructions":[{"text":"Mix the ingredients"}]}'

printf '\nIn Supabase, confirm Salt is position 0 and Flour is position 1.\n'
read -r -p "Press Return to continue with conflict and deletion checks. "

request "5. Reject stale update" 409 \
  -X PUT "$BASE/v1/recipes/$RECIPE_ID" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"title":"Stale overwrite","status":"published","expected_version":2,"ingredients":[{"text":"Flour"}],"instructions":[{"text":"Mix the ingredients"}]}'

request "6. Delete recipe" 200 \
  -X DELETE "$BASE/v1/recipes/$RECIPE_ID" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"expected_version":3}'
DELETED=1

printf '\nCheckpoint calls passed. Confirm the recipe and its children are absent in Supabase.\n'
