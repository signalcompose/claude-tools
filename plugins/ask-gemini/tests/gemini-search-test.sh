#!/bin/bash
set -uo pipefail

TEST_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) || exit 1
PLUGIN_DIR=${ASK_GEMINI_PLUGIN_DIR:-$(cd -- "$TEST_DIR/.." && pwd)}
CHECK="$PLUGIN_DIR/scripts/check-gemini.sh"
SEARCH="$PLUGIN_DIR/scripts/gemini-search.sh"

if [[ ! -x /usr/bin/jq ]]; then
    printf '%s\n' 'SKIP: /usr/bin/jq is required to replay the Gemini API fixtures.'
    exit 0
fi

REAL_BIN="$HOME/.local/bin/gemini-api"
if [[ ! -x $REAL_BIN ]]; then
    REAL_BIN=$(type -P gemini-api || true)
fi
OUTER_TIMEOUT=$(type -P gtimeout || type -P timeout || true)

TMP_ROOT=${TEST_TMPDIR:-${TMPDIR:-/tmp}}
mkdir -p -- "$TMP_ROOT" || exit 1
WORK=$(mktemp -d "$TMP_ROOT/ask-gemini-tests.XXXXXXXX") || exit 1
trap 'find "$WORK" -depth -delete' EXIT
FAKE_DIR="$WORK/bin"
mkdir -p -- "$FAKE_DIR" "$WORK/home" "$WORK/real-home" || exit 1
cp "$TEST_DIR/fake-bin/gemini-api" "$FAKE_DIR/gemini-api" || exit 1

export HOME="$WORK/home"
export PATH="$FAKE_DIR:/usr/bin:/bin"
export GEMINI_API_KEY=SENTINEL-KEY-0123456789
export FAKE_GA_FIXTURES="$TEST_DIR/fixtures"
export FAKE_GA_REAL_BIN="$REAL_BIN"
export FAKE_GA_REAL_HOME="$WORK/real-home"
unset ASK_GEMINI_MODEL ASK_GEMINI_TIMEOUT
unset FAKE_GA_MODE FAKE_GA_KEY_SOURCE FAKE_GA_TOKEN_SOURCE

PASS=0
FAIL=0
SKIP=0
RUN_NUMBER=0

run() {
    RUN_NUMBER=$((RUN_NUMBER + 1))
    export FAKE_GA_LOG="$WORK/$RUN_NUMBER.argv"
    STDOUT="$WORK/$RUN_NUMBER.stdout"
    STDERR="$WORK/$RUN_NUMBER.stderr"
    STATUS=0
    /bin/bash "$@" >"$STDOUT" 2>"$STDERR" || STATUS=$?
}

record() {
    if [[ $2 == 0 ]]; then
        printf 'PASS: %s\n' "$1"
        PASS=$((PASS + 1))
    else
        printf 'FAIL: %s (last exit=%s)\n' "$1" "$STATUS"
        FAIL=$((FAIL + 1))
    fi
}

skip() {
    printf 'SKIP: %s\n' "$1"
    SKIP=$((SKIP + 1))
}

has_arg() {
    grep -Fxq -- "$1" "$FAKE_GA_LOG"
}

error_contains() {
    grep -Fq -- "$1" "$STDERR"
}

argv_contract() {
    local arg
    for arg in generate --stdin --no-interactive --stream=false --store=false \
        -o json --raw-output --model=gemini-flash-latest --timeout 120s --jq --body \
        '{"tools":[{"type":"google_search"},{"type":"url_context"}]}'; do
        has_arg "$arg" || return 1
    done
    for arg in --api-key --access-token --debug -d --include-headers "$1"; do
        if has_arg "$arg"; then return 1; fi
    done
    cmp -s "$FAKE_GA_LOG.stdin" <(printf '%s\n' "$1")
}

run "$SEARCH"
[[ $STATUS == 2 && ! -e $FAKE_GA_LOG && ! -s $STDOUT ]] && error_contains 'Usage:'
record 'T01 no query' "$?"

run "$SEARCH" $' \t\r\n'
[[ $STATUS == 2 && ! -e $FAKE_GA_LOG && ! -s $STDOUT ]] && error_contains 'Usage:'
record 'T02 whitespace-only query' "$?"

PATH=/usr/bin:/bin run "$SEARCH" query
[[ $STATUS == 1 && ! -s $STDOUT ]] && error_contains 'GitHub release' && error_contains checksums.txt
record 'T03 missing CLI' "$?"

passed=0
for script in "$CHECK" "$SEARCH"; do
    FAKE_GA_KEY_SOURCE='unset' run "$script" query
    [[ $STATUS == 3 && ! -s $STDOUT ]] && ! has_arg generate &&
        error_contains 'GEMINI_API_KEY' || passed=1
done
record 'T04 unset credentials stop the check and search' "$passed"

passed=0
run "$CHECK"
[[ $STATUS == 0 && ! -s $STDOUT ]] && error_contains 'credential source: env' &&
    ! grep -Fq -e SENTINEL -e '******' "$STDERR" || passed=1
for source in keyring config; do
    FAKE_GA_KEY_SOURCE=unset FAKE_GA_TOKEN_SOURCE=$source run "$CHECK"
    [[ $STATUS == 0 && ! -s $STDOUT ]] && error_contains "credential source: $source" || passed=1
done
FAKE_GA_KEY_SOURCE=error run "$CHECK"
[[ $STATUS == 1 && ! -s $STDOUT ]] && error_contains 'Synthetic whoami error.' || passed=1
record 'T05 standalone check reports only the credential source' "$passed"

expected_answer() {
    printf '%s\n' 'First finding.' 'Second finding.' '' 'Sources:' \
        '- https://example.com/b' '- https://example.com/a'
}

run "$SEARCH" 'exact search query'
[[ $STATUS == 0 ]] && cmp -s "$STDOUT" <(expected_answer) && error_contains 'Synthetic CLI notice.'
record 'T06 exact answer and ordered, deduplicated sources' "$?"

argv_contract 'exact search query'
record 'T07 CLI arguments and stdin contract' "$?"

passed=0
# The dollar sign and backticks are literal test inputs.
# shellcheck disable=SC2016
for query in 'what is $HOME `id`' '--help me' $'line one\r\nline two'; do
    run "$SEARCH" "$query"
    normalized=${query//$'\r'/ }
    normalized=${normalized//$'\n'/ }
    [[ $STATUS == 0 ]] && cmp -s "$FAKE_GA_LOG.stdin" <(printf '%s\n' "$normalized") || passed=1
done
run "$SEARCH" 'separate' 'arguments'
[[ $STATUS == 0 ]] && cmp -s "$FAKE_GA_LOG.stdin" <(printf '%s\n' 'separate arguments') || passed=1
record 'T09 shell metacharacters, leading hyphen, CR/LF, and multiple arguments' "$passed"

passed=0
ASK_GEMINI_MODEL=gemini-4-neon run "$SEARCH" query
[[ $STATUS == 0 ]] && has_arg --model=gemini-4-neon || passed=1
for model in 'bad model' ''; do
    ASK_GEMINI_MODEL=$model run "$SEARCH" query
    [[ $STATUS == 2 && ! -e $FAKE_GA_LOG && ! -s $STDOUT ]] || passed=1
done
record 'T10 model override and validation' "$passed"

passed=0
ASK_GEMINI_TIMEOUT=30 run "$SEARCH" query
[[ $STATUS == 0 ]] && has_arg 30s || passed=1
for timeout in abc 0 ''; do
    ASK_GEMINI_TIMEOUT=$timeout run "$SEARCH" query
    [[ $STATUS == 2 && ! -e $FAKE_GA_LOG && ! -s $STDOUT ]] || passed=1
done
record 'T11 timeout override and validation' "$passed"

passed=0
for mode in 429 429-status; do
    FAKE_GA_MODE=$mode run "$SEARCH" query
    [[ $STATUS == 4 && ! -s $STDOUT ]] && error_contains 'exceeded your current quota' &&
        error_contains 'quota or billing' && error_contains WebSearch || passed=1
done
record 'T12 rate limit forwards the error and suggests WebSearch' "$passed"

passed=0
for mode in auth auth-message auth-exit; do
    FAKE_GA_MODE=$mode run "$SEARCH" query
    expected_error='API key not valid'
    if [[ $mode == auth-exit ]]; then expected_error='Synthetic authentication failure.'; fi
    [[ $STATUS == 3 && ! -s $STDOUT ]] && error_contains "$expected_error" &&
        error_contains GEMINI_API_KEY || passed=1
done
record 'T13 authentication failure forwards the diagnostic' "$passed"

FAKE_GA_MODE=runtime run "$SEARCH" query
[[ $STATUS == 1 && ! -s $STDOUT ]] && error_contains 'Synthetic CLI runtime error.' &&
    error_contains 'Partial CLI output.'
record 'T14 runtime failure forwards stderr and any partial stdout' "$?"

FAKE_GA_MODE=usage run "$SEARCH" query
[[ $STATUS == 1 && ! -s $STDOUT ]] && error_contains 'rejected the arguments'
record 'T15 CLI usage failure reports a compatibility problem' "$?"

FAKE_GA_MODE=incomplete run "$SEARCH" query
[[ $STATUS == 5 && ! -s $STDOUT ]] && error_contains 'status=incomplete' &&
    error_contains 'steps=model_output' && error_contains 'Partial answer (status=incomplete):' &&
    error_contains 'A partial finding.'
record 'T16 incomplete status forwards the partial answer' "$?"

FAKE_GA_MODE=failed run "$SEARCH" query
[[ $STATUS == 5 && ! -s $STDOUT ]] && error_contains 'did not complete (status=failed;' &&
    ! error_contains 'Partial answer'
record 'T17 failed status without an answer' "$?"

FAKE_GA_MODE=empty run "$SEARCH" query
[[ $STATUS == 5 && ! -s $STDOUT ]] && error_contains 'empty answer' &&
    error_contains 'steps=google_search_result,model_output'
record 'T18 completed status with a whitespace-only answer' "$?"

passed=0
FAKE_GA_MODE=no-citations run "$SEARCH" query
[[ $STATUS == 0 ]] && cmp -s "$STDOUT" <(printf '%s\n' 'An answer without citations.') &&
    error_contains 'NOTE: no url_citation annotations' || passed=1
FAKE_GA_MODE=inline-sources run "$SEARCH" query
[[ $STATUS == 0 ]] && cmp -s "$STDOUT" <(printf '%s\n' 'An answer without citations.' '' 'Sources:' '- https://example.com/inline') &&
    error_contains 'NOTE: no url_citation annotations' || passed=1
record 'T19 no URL citations, even when the answer has an inline Sources heading' "$passed"

FAKE_GA_MODE=garbage run "$SEARCH" query
[[ $STATUS == 1 && ! -s $STDOUT ]] && error_contains 'Unexpected gemini-api output format' &&
    error_contains 'Unexpected first line' && error_contains 'Unexpected final line'
record 'T20 unexpected response format forwards the whole output' "$?"

if [[ -n $OUTER_TIMEOUT ]]; then
    ln -s "$OUTER_TIMEOUT" "$FAKE_DIR/gtimeout" || exit 1
    start=$SECONDS
    FAKE_GA_MODE=sleep ASK_GEMINI_TIMEOUT=1 run "$SEARCH" query
    [[ $STATUS == 124 && $((SECONDS - start)) -lt 8 && ! -s $STDOUT ]] &&
        error_contains 'timed out after 1 seconds'
    record 'T21 outer timeout' "$?"
else
    skip 'T21 gtimeout and timeout are unavailable'
fi

FAKE_GA_MODE=http-timeout run "$SEARCH" query
[[ $STATUS == 124 && ! -s $STDOUT ]] && error_contains 'context deadline exceeded' &&
    error_contains 'timed out after 120 seconds'
record 'T22 HTTP timeout' "$?"

if [[ -x $REAL_BIN ]]; then
    FAKE_GA_MODE=contract run "$SEARCH" 'contract query'
    [[ $STATUS == 0 && -f $FAKE_GA_LOG.dry-run.rc ]] &&
        cmp -s "$FAKE_GA_LOG.dry-run.rc" <(printf '0\n') &&
        /usr/bin/jq -e '
            .dry_run == true and
            .request.headers["X-Goog-Api-Key"] == ["[REDACTED]"] and
            (.request.body |
                .model == "gemini-flash-latest" and .store == false and .stream == false and
                .tools == [{"type":"google_search"},{"type":"url_context"}] and
                (.system_instruction | contains("Use Google Search")) and
                .input == [{"type":"user_input","content":[{"type":"text","text":"contract query"}]}]
            )
        ' "$FAKE_GA_LOG.dry-run" >/dev/null 2>&1
    record 'T23 real CLI dry-run accepts the request and compiles gojq' "$?"
else
    skip 'T23 real gemini-api is unavailable'
fi

run "$SEARCH" query
[[ $STATUS == 0 ]] && cmp -s "$STDOUT" <(expected_answer)
record 'T24 default settings work under /bin/bash with nounset' "$?"

# Check every invocation, including the error branches and contract test.
if compgen -G "$WORK/*.key-in-argv" >/dev/null || grep -rFq -- SENTINEL "$WORK"; then
    record 'T08 sentinel stays out of argv, stdout, and stderr' 1
else
    record 'T08 sentinel stays out of argv, stdout, and stderr' 0
fi

if (( SKIP > 0 )); then
    printf '%s skipped\n' "$SKIP"
fi
printf '%s passed, %s failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
