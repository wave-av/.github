#!/usr/bin/env bash
# Regression: Stripe webhook signing secrets (whsec_) must BLOCK even when
# they are not next to a generic "secret"/"key" identifier that gitleaks'
# generic-api-key rule needs. Constructs fixture values at runtime so this
# file never contains a contiguous webhook-secret pattern.
set -euo pipefail

POLICY="$(cd "$(dirname "$0")" && pwd)/content-policy.sh"
command -v python3 >/dev/null 2>&1 || { echo "whsec-selftest: python3 required"; exit 2; }
command -v rg >/dev/null 2>&1 || { echo "whsec-selftest: rg required"; exit 2; }

REST="$(python3 -c 'import secrets,string; a=string.ascii_letters+string.digits; print("".join(secrets.choice(a) for _ in range(32)))')"
PREFIX="whsec"
MID="_"
KEY="${PREFIX}${MID}${REST}"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/prg-whsec.XXXXXX")"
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
printf "export const signing = '%s'\n" "$KEY" > "$WORKDIR/bare/src/webhook.ts"
expect_block bare-js-literal "$WORKDIR/bare"

mkdir -p "$WORKDIR/json/src"
printf '{"signing":"%s"}\n' "$KEY" > "$WORKDIR/json/src/cfg.json"
expect_block json-no-keyword "$WORKDIR/json"

mkdir -p "$WORKDIR/docs"
printf 'Set the Stripe webhook secret (whsec_) from the dashboard.\n' > "$WORKDIR/docs/setup.md"
expect_ok docs-prefix-only "$WORKDIR/docs"

mkdir -p "$WORKDIR/clean/src"
printf "export const signing = process.env.STRIPE_WEBHOOK_SECRET\n" > "$WORKDIR/clean/src/webhook.ts"
expect_ok clean-env-ref "$WORKDIR/clean"

if (( fail > 0 )); then
  echo "whsec-selftest: $fail case(s) failed"
  exit 1
fi
echo "whsec-selftest: all cases passed"
