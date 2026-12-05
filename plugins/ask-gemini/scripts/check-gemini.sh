#!/bin/bash
# Verify the CLI and report only the source of its credentials.

ask_gemini_resolve_bin() {
    if GEMINI_API_BIN=$(command -v gemini-api); then
        return 0
    fi
    if [[ -n ${HOME:-} && -x "$HOME/.local/bin/gemini-api" ]]; then
        GEMINI_API_BIN="$HOME/.local/bin/gemini-api"
        return 0
    fi
    return 1
}

ask_gemini_check() {
    local credential_source

    if ! ask_gemini_resolve_bin; then
        cat >&2 <<'INSTALL'
ERROR: gemini-api is not installed.
Download your platform's archive and checksums.txt from the same GitHub release:
  https://github.com/google-gemini/gemini-api-cli/releases/tag/v0.6.0
In the download directory, run shasum -a 256 -c --ignore-missing checksums.txt
(or sha256sum -c --ignore-missing checksums.txt). Confirm your archive reports OK
before extracting it and putting gemini-api on PATH or in ~/.local/bin.
Official installer (runs without verifying the archive checksum):
  curl -fsSL https://raw.githubusercontent.com/google-gemini/gemini-api-cli/main/scripts/install.sh | bash
Earlier versions of this plugin used agy (Antigravity CLI); it is no longer used.
INSTALL
        return 1
    fi

    credential_source=$("$GEMINI_API_BIN" whoami --no-interactive --color never --jq '
        if (.credentials? // null | type) == "object" then
            [.credentials["api-key"].source, .credentials["access-token"].source]
            | map(select(. != null and . != "unset")) | .[0] // "unset"
        else
            "unexpected-credentials-shape"
        end
    ') || return 1
    case "$credential_source" in
        env|keyring|config)
            printf 'OK: gemini-api at %s; credential source: %s\n' "$GEMINI_API_BIN" "$credential_source" >&2
            ;;
        unset)
            printf '%s\n' 'ERROR: No Gemini API credentials. Use export GEMINI_API_KEY=… or run gemini-api configure.' >&2
            return 3
            ;;
        unexpected-credentials-shape)
            printf '%s\n' 'ERROR: Unexpected gemini-api whoami format (expected 0.6.0).' >&2
            return 1
            ;;
        *)
            printf '%s\n' 'ERROR: Unexpected credential source from gemini-api whoami.' >&2
            return 1
            ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    ask_gemini_check
    exit $?
fi
