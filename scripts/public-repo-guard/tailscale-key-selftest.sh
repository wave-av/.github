#!/usr/bin/env bash
# Regression: Tailscale auth/API/client keys (tskey-auth-/tskey-api-/tskey-client-)
# must BLOCK even as a bare JS literal, keyword-less JSON value, or assignment.
# gitleaks 8.30.1 has no tskey rule; generic-api-key also misses these values
# (no dedicated prefix, and the structured key often fails the entropy filter).
# Constructs fixture values at runtime so this file never contains a contiguous key.
set -euo pipefail

POLICY="$(cd "$(dirname "$0")" && pwd)/content-policy.sh"
command -v python3 >/dev/null 2>&1 || { echo "tailscale-key-selftest: python3 required"; exit 2; }
command -v rg >/dev/null 2>&1 || { echo "tailscale-key-selftest: rg required"; exit 2; }

# Opaque key: tskey-<kind>-<id>-<secret> (documented Tailscale credential shape).
BODY="$(python3 -c 'import secrets,string; a=string.ascii_letters+string.digits
id_="".join(secrets.choice(a) for _ in range(12))
sec="".join(secrets.choice(a) for _ in range(32))
print(id_+"-"+sec)')"
P="tskey"
KIND="auth"
KEY="${P}-${KIND}-${BODY}"
API_KIND="api"
API_KEY="${P}-${API_KIND}-${BODY}"
CLIENT_KIND="client"
CLIENT_KEY="${P}-${CLIENT_KIND}-${BODY}"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/prg-tskey.XXXXXX")"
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
printf "export const k = '%s'\n" "$KEY" > "$WORKDIR/bare/src/secrets.ts"
expect_block bare-js-auth "$WORKDIR/bare"

mkdir -p "$WORKDIR/json/src"
printf '{"node":"%s"}\n' "$KEY" > "$WORKDIR/json/src/cfg.json"
expect_block json-no-keyword "$WORKDIR/json"

mkdir -p "$WORKDIR/assign/src"
printf 'TAILSCALE_AUTHKEY=%s\n' "$KEY" > "$WORKDIR/assign/src/ci.env"
expect_block assign-authkey "$WORKDIR/assign"

mkdir -p "$WORKDIR/api/src"
printf "export const k = '%s'\n" "$API_KEY" > "$WORKDIR/api/src/secrets.ts"
expect_block bare-js-api "$WORKDIR/api"

mkdir -p "$WORKDIR/client/src"
printf "export const k = '%s'\n" "$CLIENT_KEY" > "$WORKDIR/client/src/secrets.ts"
expect_block bare-js-client "$WORKDIR/client"

mkdir -p "$WORKDIR/docs"
printf 'Tailscale auth keys start with tskey-auth- and API keys start with tskey-api-.\n' > "$WORKDIR/docs/setup.md"
expect_ok docs-prefix-only "$WORKDIR/docs"

mkdir -p "$WORKDIR/clean/src"
printf "export const k = process.env.TS_AUTHKEY\n" > "$WORKDIR/clean/src/secrets.ts"
expect_ok clean-env-ref "$WORKDIR/clean"

if (( fail > 0 )); then
  echo "tailscale-key-selftest: $fail case(s) failed"
  exit 1
fi
echo "tailscale-key-selftest: all cases passed"
