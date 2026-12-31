#!/usr/bin/env bash
# Regression: Groq API keys (gsk_ + 50+ alphanum) must BLOCK even as a bare
# JS literal, keyword-less JSON value, or assignment without a generic
# secret/key/token identifier. gitleaks 8.30.1 has no gsk_ rule;
# generic-api-key does not fire on a bare JS/JSON value. Constructs fixture
# values at runtime so this file never contains a contiguous live-shaped token.
set -euo pipefail

POLICY="$(cd "$(dirname "$0")" && pwd)/content-policy.sh"
command -v python3 >/dev/null 2>&1 || { echo "groq-token-selftest: python3 required"; exit 2; }
command -v rg >/dev/null 2>&1 || { echo "groq-token-selftest: rg required"; exit 2; }

BODY="$(python3 -c 'import secrets,string
a=string.ascii_letters+string.digits
print("".join(secrets.choice(a) for _ in range(56)))')"
TOKEN="gsk_${BODY}"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/prg-gsk.XXXXXX")"
trap 'rm -rf "$WORKDIR"' EXIT
fail=0

expect_block() {
  local name="$1" dir="$2"
  if bash "$POLICY" "$dir" >/dev/null 2>&1; then
    echo "FAIL $name: expected BLOCK, got OK"
    fail=$((fail + 1))
  else
    echo "PASS $name: BLOCK"
  fi
}

expect_ok() {
  local name="$1" dir="$2"
  if bash "$POLICY" "$dir" >/dev/null 2>&1; then
    echo "PASS $name: OK"
  else
    echo "FAIL $name: expected OK, got BLOCK"
    fail=$((fail + 1))
  fi
}

mkdir -p "$WORKDIR/bare/src"
printf "export const token = '%s'\n" "$TOKEN" > "$WORKDIR/bare/src/groq.ts"
expect_block bare-js "$WORKDIR/bare"

mkdir -p "$WORKDIR/json/src"
printf '{"node":"%s"}\n' "$TOKEN" > "$WORKDIR/json/src/cfg.json"
expect_block json-no-keyword "$WORKDIR/json"

mkdir -p "$WORKDIR/assign/src"
printf 'export GROQ=%s\n' "$TOKEN" > "$WORKDIR/assign/src/ci.env"
expect_block assign-no-generic-keyword "$WORKDIR/assign"

mkdir -p "$WORKDIR/docs"
printf 'Example prefix only: gsk_\n' > "$WORKDIR/docs/setup.md"
expect_ok docs-prefix-only "$WORKDIR/docs"

mkdir -p "$WORKDIR/clean/src"
printf "export const token = process.env.GROQ_API_KEY\n" > "$WORKDIR/clean/src/groq.ts"
expect_ok clean-env-ref "$WORKDIR/clean"

if (( fail > 0 )); then
  echo "groq-token-selftest: $fail case(s) failed"
  exit 1
fi
echo "groq-token-selftest: all cases passed"
