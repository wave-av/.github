#!/usr/bin/env bash
# Regression: Doppler service/CLI/audit tokens must BLOCK even when they are
# not next to a generic "secret"/"token" identifier that gitleaks'
# generic-api-key rule needs, and even when the config slug is `dev`/`test`
# (those substrings trip the WAVE gitleaks placeholder allowlist).
# Constructs fixture values at runtime so this file never contains a
# contiguous Doppler token.
set -euo pipefail

POLICY="$(cd "$(dirname "$0")" && pwd)/content-policy.sh"
command -v python3 >/dev/null 2>&1 || { echo "doppler-selftest: python3 required"; exit 2; }
command -v rg >/dev/null 2>&1 || { echo "doppler-selftest: rg required"; exit 2; }

REST="$(python3 -c 'import secrets,string; a=string.ascii_letters+string.digits; print("".join(secrets.choice(a) for _ in range(43)))')"
P="dp"
D="."
ST="st"
SA="sa"
ENV_PRD="prd"
ENV_DEV="dev"
ST_PRD="${P}${D}${ST}${D}${ENV_PRD}${D}${REST}"
ST_DEV="${P}${D}${ST}${D}${ENV_DEV}${D}${REST}"
SA_KEY="${P}${D}${SA}${D}${REST}"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/prg-doppler.XXXXXX")"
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
printf "export const token = '%s'\n" "$ST_PRD" > "$WORKDIR/bare/src/secrets.ts"
expect_block bare-js-service-prd "$WORKDIR/bare"

mkdir -p "$WORKDIR/json/src"
printf '{"endpoint":"%s"}\n' "$ST_PRD" > "$WORKDIR/json/src/cfg.json"
expect_block json-no-keyword "$WORKDIR/json"

mkdir -p "$WORKDIR/dev/src"
printf 'DOPPLER_TOKEN=%s\n' "$ST_DEV" > "$WORKDIR/dev/src/ci.env"
expect_block assign-service-dev "$WORKDIR/dev"

mkdir -p "$WORKDIR/sa/src"
printf "export const token = '%s'\n" "$SA_KEY" > "$WORKDIR/sa/src/sa.ts"
expect_block bare-js-service-account "$WORKDIR/sa"

mkdir -p "$WORKDIR/docs"
printf 'Doppler service tokens start with dp.st. and personal tokens with dp.pt.\n' > "$WORKDIR/docs/setup.md"
expect_ok docs-prefix-only "$WORKDIR/docs"

mkdir -p "$WORKDIR/clean/src"
printf "export const token = process.env.DOPPLER_TOKEN\n" > "$WORKDIR/clean/src/secrets.ts"
expect_ok clean-env-ref "$WORKDIR/clean"

if (( fail > 0 )); then
  echo "doppler-selftest: $fail case(s) failed"
  exit 1
fi
echo "doppler-selftest: all cases passed"
