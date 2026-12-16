#!/usr/bin/env bash
# Regression: Buildkite API/agent/cluster tokens (bkua_/bkct_/bkar_/bktr_)
# must BLOCK even as a bare JS literal or keyword-less JSON value.
# gitleaks 8.30.1 has no Buildkite rule; generic-api-key only fires when a
# nearby identifier contains secret/key/token.
# Constructs fixture values at runtime so this file never contains a contiguous token.
set -euo pipefail

POLICY="$(cd "$(dirname "$0")" && pwd)/content-policy.sh"
command -v python3 >/dev/null 2>&1 || { echo "buildkite-token-selftest: python3 required"; exit 2; }
command -v rg >/dev/null 2>&1 || { echo "buildkite-token-selftest: rg required"; exit 2; }

# Opaque body: 40 chars of base64url, above Buildkite's 24-char redactor floor.
BODY="$(python3 -c 'import secrets,string
a=string.ascii_letters+string.digits+"-_"
print("".join(secrets.choice(a) for _ in range(40)))')"
UA="bkua_${BODY}"
CT="bkct_${BODY}"
AR="bkar_${BODY}"
TR="bktr_${BODY}"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/prg-bkua.XXXXXX")"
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
printf "export const k = '%s'\n" "$UA" > "$WORKDIR/bare/src/secrets.ts"
expect_block bare-js-ua "$WORKDIR/bare"

mkdir -p "$WORKDIR/json/src"
printf '{"node":"%s"}\n' "$UA" > "$WORKDIR/json/src/cfg.json"
expect_block json-no-keyword "$WORKDIR/json"

mkdir -p "$WORKDIR/assign/src"
printf 'BUILDKITE_API_TOKEN=%s\n' "$UA" > "$WORKDIR/assign/src/ci.env"
expect_block assign-api "$WORKDIR/assign"

mkdir -p "$WORKDIR/admin/src"
printf 'BUILDKITE_ADMIN_TOKEN=%s\n' "$UA" > "$WORKDIR/admin/src/ci.env"
expect_block assign-admin "$WORKDIR/admin"

mkdir -p "$WORKDIR/ct/src"
printf "export const k = '%s'\n" "$CT" > "$WORKDIR/ct/src/secrets.ts"
expect_block bare-js-ct "$WORKDIR/ct"

mkdir -p "$WORKDIR/agent/src"
printf 'BUILDKITE_AGENT_TOKEN=%s\n' "$CT" > "$WORKDIR/agent/src/ci.env"
expect_block assign-agent "$WORKDIR/agent"

mkdir -p "$WORKDIR/ar/src"
printf "export const t = '%s'\n" "$AR" > "$WORKDIR/ar/src/agent.ts"
expect_block bare-js-ar "$WORKDIR/ar"

mkdir -p "$WORKDIR/tr/src"
printf "export const t = '%s'\n" "$TR" > "$WORKDIR/tr/src/trigger.ts"
expect_block bare-js-tr "$WORKDIR/tr"

mkdir -p "$WORKDIR/docs"
printf 'Buildkite API tokens start with bkua_ and cluster tokens start with bkct_.\n' > "$WORKDIR/docs/setup.md"
expect_ok docs-prefix-only "$WORKDIR/docs"

mkdir -p "$WORKDIR/clean/src"
printf "export const k = process.env.BUILDKITE_API_TOKEN\n" > "$WORKDIR/clean/src/secrets.ts"
expect_ok clean-env-ref "$WORKDIR/clean"

if (( fail > 0 )); then
  echo "buildkite-token-selftest: $fail case(s) failed"
  exit 1
fi
echo "buildkite-token-selftest: all cases passed"
