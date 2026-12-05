# Gemini API test fixtures

`429.json` reproduces a real rate-limit error supplied with issue #296 and contains
no credentials. The other JSON fixtures are synthetic. The success and status
fixtures are modeled on the content and annotation types (`$defs`) in the CLI's
`generate --schema` output, which describes the request body. They have not been
compared with live responses; that check waits until billing is enabled. `auth.json` models
an invalid key.
