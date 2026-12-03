#!/bin/bash

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SEARCH_SCRIPT="${PLUGIN_DIR}/scripts/gemini-search.sh"

TMP_BASE="${TEST_TMPDIR:-${TMPDIR:-/tmp}}"
mkdir -p "$TMP_BASE"
TMP_DIR="$(mktemp -d "${TMP_BASE%/}/gemini-search-test.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

# Isolate HOME so tests never touch the user's real home directory or real ~/.local/bin/agy
export HOME="${TMP_DIR}/home"
mkdir -p "$HOME"

STUB_BIN="${TMP_DIR}/bin"
mkdir -p "$STUB_BIN"

cat <<'EOF' > "${STUB_BIN}/agy"
#!/bin/bash
if [ "${1:-}" = "--version" ]; then
    echo "agy 0.0-stub"
    exit 0
fi

if [ -n "${STUB_LOG_DIR:-}" ]; then
    printf '%s\n' "$@" > "${STUB_LOG_DIR}/args.txt"
    pwd -P > "${STUB_LOG_DIR}/pwd.txt"
    if [ -t 0 ]; then
        echo "tty" > "${STUB_LOG_DIR}/stdin.txt"
    else
        echo "not-tty" > "${STUB_LOG_DIR}/stdin.txt"
    fi
fi

if [ -n "${STUB_STDOUT+x}" ]; then
    printf '%s\n' "$STUB_STDOUT"
else
    echo "stub search result"
fi

exit "${STUB_EXIT_CODE:-0}"
EOF
chmod +x "${STUB_BIN}/agy"

PASS=0
FAIL=0

record_pass() {
    local name=$1
    printf 'PASS: %s\n' "$name"
    PASS=$((PASS + 1))
}

record_fail() {
    local name=$1
    local detail=$2
    printf 'FAIL: %s (%s)\n' "$name" "$detail"
    FAIL=$((FAIL + 1))
}

# Helper: find the 1-based line number of the first exact match in a file
find_line() {
    local file=$1
    local target=$2
    local lineno=0
    local line
    while IFS= read -r line; do
        lineno=$((lineno + 1))
        if [ "$line" = "$target" ]; then
            printf '%d\n' "$lineno"
            return 0
        fi
    done < "$file"
    return 1
}

# Helper: read the Nth line (1-based) of a file
get_line() {
    local file=$1
    local target_line=$2
    local lineno=0
    local line
    while IFS= read -r line; do
        lineno=$((lineno + 1))
        if [ "$lineno" -eq "$target_line" ]; then
            printf '%s\n' "$line"
            return 0
        fi
    done < "$file"
    return 1
}

# --- Test 1, 2, 3: Default run checks safety args, working dir, and non-TTY stdin ---
T1_DIR="${TMP_DIR}/t1"
T1_SEARCH="${T1_DIR}/search"
T1_LOG="${T1_DIR}/log"
mkdir -p "$T1_SEARCH" "$T1_LOG"
T1_SEARCH_REAL="$(cd "$T1_SEARCH" && pwd -P)"

PATH="${STUB_BIN}:${PATH}" \
AGY_SEARCH_DIR="$T1_SEARCH" \
STUB_LOG_DIR="$T1_LOG" \
AGY_MODEL="" \
    bash "$SEARCH_SCRIPT" "hello world query" > "${T1_DIR}/stdout.txt" 2> "${T1_DIR}/stderr.txt"
T1_STATUS=$?

# Test 1: --sandbox present, --settings followed by {"toolPermission":"strict"}, --print followed by prompt
T1_OK=0
if [ "$T1_STATUS" -eq 0 ] && [ -f "${T1_LOG}/args.txt" ]; then
    SANDBOX_LINE="$(find_line "${T1_LOG}/args.txt" "--sandbox" || true)"
    SETTINGS_LINE="$(find_line "${T1_LOG}/args.txt" "--settings" || true)"
    PRINT_LINE="$(find_line "${T1_LOG}/args.txt" "--print" || true)"
    if [ -n "$SANDBOX_LINE" ] && [ -n "$SETTINGS_LINE" ] && [ -n "$PRINT_LINE" ]; then
        SETTINGS_VAL="$(get_line "${T1_LOG}/args.txt" "$((SETTINGS_LINE + 1))" || true)"
        PRINT_VAL="$(get_line "${T1_LOG}/args.txt" "$((PRINT_LINE + 1))" || true)"
        if [ "$SETTINGS_VAL" = '{"toolPermission":"strict"}' ] && \
           [ "$PRINT_VAL" = "WebSearch: hello world query" ]; then
            T1_OK=1
        fi
    fi
fi
if [ "$T1_OK" -eq 1 ]; then
    record_pass '1. Safety flags (--sandbox, --settings strict) and --print prompt are passed'
else
    record_fail '1. Safety flags (--sandbox, --settings strict) and --print prompt are passed' \
        "status=${T1_STATUS} args=$(tr '\n' '|' < "${T1_LOG}/args.txt" 2>/dev/null || echo missing)"
fi

# Test 2: Working directory equals AGY_SEARCH_DIR
T2_PWD="$(cat "${T1_LOG}/pwd.txt" 2>/dev/null || true)"
if [ "$T1_STATUS" -eq 0 ] && [ "$T2_PWD" = "$T1_SEARCH_REAL" ]; then
    record_pass '2. Working directory matches AGY_SEARCH_DIR'
else
    record_fail '2. Working directory matches AGY_SEARCH_DIR' \
        "expected=${T1_SEARCH_REAL} actual=${T2_PWD}"
fi

# Test 3: stdin is not a TTY
T3_STDIN="$(cat "${T1_LOG}/stdin.txt" 2>/dev/null || true)"
if [ "$T1_STATUS" -eq 0 ] && [ "$T3_STDIN" = "not-tty" ]; then
    record_pass '3. Stdin passed to agy is not a TTY'
else
    record_fail '3. Stdin passed to agy is not a TTY' "actual=${T3_STDIN}"
fi

# --- Test 4: AGY_MODEL=x passes --model x alongside safety flags ---
T4_DIR="${TMP_DIR}/t4"
T4_SEARCH="${T4_DIR}/search"
T4_LOG="${T4_DIR}/log"
mkdir -p "$T4_SEARCH" "$T4_LOG"

PATH="${STUB_BIN}:${PATH}" \
AGY_SEARCH_DIR="$T4_SEARCH" \
STUB_LOG_DIR="$T4_LOG" \
AGY_MODEL="x" \
    bash "$SEARCH_SCRIPT" "model test" > "${T4_DIR}/stdout.txt" 2> "${T4_DIR}/stderr.txt"
T4_STATUS=$?

T4_OK=0
if [ "$T4_STATUS" -eq 0 ] && [ -f "${T4_LOG}/args.txt" ]; then
    SANDBOX_LINE="$(find_line "${T4_LOG}/args.txt" "--sandbox" || true)"
    SETTINGS_LINE="$(find_line "${T4_LOG}/args.txt" "--settings" || true)"
    MODEL_LINE="$(find_line "${T4_LOG}/args.txt" "--model" || true)"
    if [ -n "$SANDBOX_LINE" ] && [ -n "$SETTINGS_LINE" ] && [ -n "$MODEL_LINE" ]; then
        SETTINGS_VAL="$(get_line "${T4_LOG}/args.txt" "$((SETTINGS_LINE + 1))" || true)"
        MODEL_VAL="$(get_line "${T4_LOG}/args.txt" "$((MODEL_LINE + 1))" || true)"
        if [ "$SETTINGS_VAL" = '{"toolPermission":"strict"}' ] && [ "$MODEL_VAL" = "x" ]; then
            T4_OK=1
        fi
    fi
fi
if [ "$T4_OK" -eq 1 ]; then
    record_pass '4. AGY_MODEL=x passes --model x along with safety flags'
else
    record_fail '4. AGY_MODEL=x passes --model x along with safety flags' \
        "status=${T4_STATUS} args=$(tr '\n' '|' < "${T4_LOG}/args.txt" 2>/dev/null || echo missing)"
fi

# --- Test 5: Minimal PATH without gtimeout or timeout still runs agy and warns ---
T5_DIR="${TMP_DIR}/t5"
T5_SEARCH="${T5_DIR}/search"
T5_LOG="${T5_DIR}/log"
T5_MINBIN="${T5_DIR}/minbin"
mkdir -p "$T5_SEARCH" "$T5_LOG" "$T5_MINBIN"

ln -s "${STUB_BIN}/agy" "${T5_MINBIN}/agy"
for cmd in bash tr sed dirname mkdir; do
    CMD_PATH="$(command -v "$cmd")"
    ln -s "$CMD_PATH" "${T5_MINBIN}/${cmd}"
done

PATH="${T5_MINBIN}" \
AGY_SEARCH_DIR="$T5_SEARCH" \
STUB_LOG_DIR="$T5_LOG" \
AGY_MODEL="" \
    "${T5_MINBIN}/bash" "$SEARCH_SCRIPT" "no timeout test" > "${T5_DIR}/stdout.txt" 2> "${T5_DIR}/stderr.txt"
T5_STATUS=$?

T5_STDOUT="$(cat "${T5_DIR}/stdout.txt")"
T5_STDERR="$(cat "${T5_DIR}/stderr.txt")"
if [ "$T5_STATUS" -eq 0 ] && \
   [ "$T5_STDOUT" = "stub search result" ] && \
   printf '%s' "$T5_STDERR" | grep -q 'WARNING: No timeout command available'; then
    record_pass '5. Runs without gtimeout/timeout and emits timeout warning'
else
    record_fail '5. Runs without gtimeout/timeout and emits timeout warning' \
        "status=${T5_STATUS} stdout=${T5_STDOUT} stderr=${T5_STDERR}"
fi

# --- Test 6: Whitespace-only output with exit 0 fails with exit 1 and error on stderr ---
T6_DIR="${TMP_DIR}/t6"
T6_SEARCH="${T6_DIR}/search"
mkdir -p "$T6_SEARCH"

PATH="${STUB_BIN}:${PATH}" \
AGY_SEARCH_DIR="$T6_SEARCH" \
AGY_MODEL="" \
STUB_STDOUT=$'   \t\n  ' \
STUB_EXIT_CODE=0 \
    bash "$SEARCH_SCRIPT" "empty answer test" > "${T6_DIR}/stdout.txt" 2> "${T6_DIR}/stderr.txt"
T6_STATUS=$?

T6_STDERR="$(cat "${T6_DIR}/stderr.txt")"
if [ "$T6_STATUS" -eq 1 ] && \
   printf '%s' "$T6_STDERR" | grep -q 'ERROR:'; then
    record_pass '6. Whitespace-only output exits 1 with error on stderr'
else
    record_fail '6. Whitespace-only output exits 1 with error on stderr' \
        "status=${T6_STATUS} stderr=${T6_STDERR}"
fi

# --- Test 7: Partial output with exit 3 exits 3 and prints partial output to stderr (F1) ---
T7_DIR="${TMP_DIR}/t7"
T7_SEARCH="${T7_DIR}/search"
mkdir -p "$T7_SEARCH"

PATH="${STUB_BIN}:${PATH}" \
AGY_SEARCH_DIR="$T7_SEARCH" \
AGY_MODEL="" \
STUB_STDOUT="partial-xyz" \
STUB_EXIT_CODE=3 \
    bash "$SEARCH_SCRIPT" "partial failure test" > "${T7_DIR}/stdout.txt" 2> "${T7_DIR}/stderr.txt"
T7_STATUS=$?

T7_STDERR="$(cat "${T7_DIR}/stderr.txt")"
if [ "$T7_STATUS" -eq 3 ] && \
   printf '%s' "$T7_STDERR" | grep -q 'agy output before the failure:' && \
   printf '%s' "$T7_STDERR" | grep -q 'partial-xyz'; then
    record_pass '7. Non-zero exit prints partial output (partial-xyz) to stderr and preserves exit code 3'
else
    record_fail '7. Non-zero exit prints partial output (partial-xyz) to stderr and preserves exit code 3' \
        "status=${T7_STATUS} stderr=${T7_STDERR}"
fi

# --- Test 8: Fake gtimeout returning 124 exits 124 with timeout message ---
T8_DIR="${TMP_DIR}/t8"
T8_SEARCH="${T8_DIR}/search"
T8_BIN="${T8_DIR}/bin"
mkdir -p "$T8_SEARCH" "$T8_BIN"

cat <<'EOF' > "${T8_BIN}/gtimeout"
#!/bin/bash
exit 124
EOF
chmod +x "${T8_BIN}/gtimeout"

PATH="${T8_BIN}:${STUB_BIN}:${PATH}" \
AGY_SEARCH_DIR="$T8_SEARCH" \
AGY_MODEL="" \
    bash "$SEARCH_SCRIPT" "timeout test" > "${T8_DIR}/combined.txt" 2>&1
T8_STATUS=$?

T8_COMBINED="$(cat "${T8_DIR}/combined.txt")"
if [ "$T8_STATUS" -eq 124 ] && \
   printf '%s' "$T8_COMBINED" | grep -q 'timed out after 300 seconds'; then
    record_pass '8. Fake gtimeout exit 124 produces exit 124 and timeout message'
else
    record_fail '8. Fake gtimeout exit 124 produces exit 124 and timeout message' \
        "status=${T8_STATUS} output=${T8_COMBINED}"
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
if [ "$FAIL" -ne 0 ]; then
    exit 1
fi
