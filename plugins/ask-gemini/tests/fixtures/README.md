# Gemini API test fixtures

`429.json` reproduces a real rate-limit error supplied with issue #296 and contains
no credentials. The other JSON fixtures are synthetic. The success and status
fixtures use shapes drawn from the CLI's `--schema` and dry-run output. Comparison
with live responses remains pending until billing is enabled. `auth.json` models
an invalid key.
