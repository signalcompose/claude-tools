#!/bin/bash
set -euo pipefail

TEST_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
PLUGIN_DIR=$(cd -- "$TEST_DIR/.." && pwd)
TMP_ROOT=${TEST_TMPDIR:-${TMPDIR:-/tmp}}
mkdir -p -- "$TMP_ROOT"
WORK=$(mktemp -d "$TMP_ROOT/ask-gemini-mutations.XXXXXXXX")
trap 'find "$WORK" -depth -delete' EXIT

COPY="$WORK/plugin"
cp -R "$PLUGIN_DIR" "$COPY"
export ASK_GEMINI_PLUGIN_DIR="$COPY"
run_tests() {
    /bin/bash "$COPY/tests/gemini-search-test.sh"
}

if ! run_tests > "$WORK/baseline.log" ||
    ! grep -Eq '^[1-9][0-9]* passed, 0 failed$' "$WORK/baseline.log"; then
    cat "$WORK/baseline.log"
    printf '%s\n' 'Baseline failed.'
    exit 1
fi
printf 'Baseline passed (%s).\n' "$(tail -n 1 "$WORK/baseline.log")"

KILLED=0
SURVIVED=0
NOT_APPLIED=0

mutate() {
    local id=$1
    local filename=$2
    local expected=$3
    shift 3
    local original="$PLUGIN_DIR/scripts/$filename"
    local target="$COPY/scripts/$filename"
    local changed="$WORK/$id.sh"
    local log="$WORK/$id.log"
    local test_id missing=''

    if ! sed "$@" "$original" > "$changed" || cmp -s "$original" "$changed"; then
        printf '%s NOT APPLIED\n' "$id"
        NOT_APPLIED=$((NOT_APPLIED + 1))
        return
    fi

    cat "$changed" > "$target"
    if run_tests > "$log" 2>&1; then
        printf '%s survived (suite exited successfully)\n' "$id"
        SURVIVED=$((SURVIVED + 1))
    else
        for test_id in $expected; do
            if ! grep -q "^FAIL: $test_id " "$log"; then
                missing="$missing $test_id"
            fi
        done
        if [[ -z $missing ]]; then
            printf '%s killed (%s)\n' "$id" "$expected"
            KILLED=$((KILLED + 1))
        else
            printf '%s survived (expected FAIL missing:%s)\n' "$id" "$missing"
            SURVIVED=$((SURVIVED + 1))
        fi
    fi
    cp -p "$original" "$target"
}

SEARCH=gemini-search.sh
CHECK=check-gemini.sh
# Keep the shell variables below literal in the generated mutants.
# shellcheck disable=SC2016
mutate M1 "$SEARCH" 'T07 T08' -e 's/generate --stdin/generate --api-key "$GEMINI_API_KEY" --stdin/'
# shellcheck disable=SC2016 # Keep the CLI path variable literal in the generated mutant.
mutate M2 "$CHECK" T05 -e '/^    credential_source=/i\
    "$GEMINI_API_BIN" whoami --no-interactive --color never >\&2
'
mutate M3 "$SEARCH" 'T16 T17' -e 's/^if .*status != status=completed.*; then$/if false; then/'
mutate M4 "$SEARCH" T18 -e 's/^if .*answer_chars == 0.*; then$/if false; then/'
mutate M5 "$SEARCH" T12 -e 's/^    elif .*rate_limit_error.*; then$/    elif false; then/'
mutate M6 "$SEARCH" T13 -e 's/^    elif .*API_KEY_INVALID.*; then$/    elif false; then/'
# shellcheck disable=SC2016 # Match the literal variable in the source file.
mutate M7 "$SEARCH" 'T12 T14' -e 's|2>"\$ERR_FILE")|2>/dev/null)|'
# shellcheck disable=SC2016 # Keep the query variable literal in the generated mutant.
mutate M8 "$SEARCH" 'T07 T09' -e 's/generate --stdin/generate/' -e 's|<<<"\$QUERY"|"$QUERY" </dev/null|'
mutate M9 "$SEARCH" 'T07 T23' -e 's/ --store=false//'
mutate M10 "$SEARCH" 'T07 T23' -e 's/{"type":"google_search"},//'
# shellcheck disable=SC2016 # Match the literal variable in the source file.
mutate M11 "$SEARCH" T16 -e 's/^        printf .*"\$body" >\&2$/        :/'
mutate M12 "$CHECK" 'T05 T06' -e '/credential source: %s/s/ >\&2$//'
mutate M13 "$SEARCH" 'T21 T22' -e 's/exit 124/exit 1/'
mutate M14 "$SEARCH" 'T23 T06' -e 's/| gsub(/| gsub[/'
mutate M15 "$SEARCH" 'T10 T11' -e 's/^if .*MODEL =~ .*; then$/if false; then/' \
    -e 's/^if .*TIMEOUT =~ .*; then$/if false; then/'

printf '%s killed, %s survived, %s NOT APPLIED\n' "$KILLED" "$SURVIVED" "$NOT_APPLIED"
(( KILLED == 15 && SURVIVED == 0 && NOT_APPLIED == 0 ))
