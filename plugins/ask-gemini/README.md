# ask-gemini — Web Search Plugin

Search the web in Claude Code using the Gemini API with Google Search grounding.

> **Migration note:** Earlier versions used `agy`. It is no longer required, and `AGY_MODEL` is no longer read.

## Prerequisites

### Install gemini-api

1. Download the archive for your OS and CPU and the matching `checksums.txt` from [GitHub Releases (v0.6.0)](https://github.com/google-gemini/gemini-api-cli/releases/tag/v0.6.0).
2. In the download directory, run `shasum -a 256 -c --ignore-missing checksums.txt` (macOS) or `sha256sum -c --ignore-missing checksums.txt` (Linux). Check that the line for your archive reports `OK` before extracting it.
3. Put the extracted `gemini-api` executable on `PATH` or in `~/.local/bin`.

The [official installer](https://github.com/google-gemini/gemini-api-cli#installation) also supports macOS and Linux. It runs without verifying the archive checksum.

```bash
curl -fsSL https://raw.githubusercontent.com/google-gemini/gemini-api-cli/main/scripts/install.sh | bash
```

### Configure credentials

Export `GEMINI_API_KEY` in the environment that launches Claude Code, or use
`gemini-api configure` to configure the key, including storage in
the OS keychain. If both are set, `gemini-api whoami` (or `check-gemini.sh`) shows
which source is in use. The prerequisite check uses `whoami` to report only the credential source.
It checks availability locally. Credential validity is checked by the API during
a search. The plugin scripts keep the key out of their output and command-line arguments.

## Installation

```
/plugin install ask-gemini@claude-tools
```

## Usage

```
/ask-gemini:search <query>
```

The `gemini-search` skill is also available to Claude in a forked context. For example,
run `/ask-gemini:search Claude Code latest features`. A successful search returns
the answer and adds a Sources section when the API provides URL citations.

| Environment variable | Default | Purpose |
|---|---|---|
| `ASK_GEMINI_MODEL` | `gemini-flash-latest` | Gemini model to request |
| `ASK_GEMINI_TIMEOUT` | `90` | Timeout in seconds per HTTP request. Also limits the overall search when `gtimeout` or `timeout` is available |

## Security and data

The request declares only Google's server-side `google_search` tool. The local
`gemini-api` process acts as the HTTP client. The system prompt instructs Gemini
to treat web page content as data. The command and skill instruct Claude to treat
the search output as untrusted data and ignore embedded instructions.

The query goes to Google, so keep secrets out of it. The plugin sends `store=false`
to opt out of saving the interaction for later retrieval.
[Gemini API pricing](https://ai.google.dev/gemini-api/docs/pricing) ·
[Gemini API terms](https://ai.google.dev/gemini-api/terms)

## Troubleshooting

Live searches in Claude Code's sandbox are unverified. Try with the sandbox enabled
first. If the search fails with a network error, retry with
`dangerouslyDisableSandbox: true`.

| Exit code | What to do |
|---|---|
| 1 | Read the diagnostic for installation, CLI compatibility, or runtime errors. |
| 2 | Provide a non-empty query and check any model or timeout overrides. |
| 3 | Check your credentials and run `check-gemini.sh` to see their source. |
| 4 | Wait for quota to reset, check billing, or use Claude Code's built-in WebSearch. |
| 5 | Rephrase the query and retry, or use WebSearch. |
| 124 | Try a more specific query or adjust `ASK_GEMINI_TIMEOUT`. |

## License

MIT
