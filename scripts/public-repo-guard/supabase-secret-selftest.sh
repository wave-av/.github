#!/usr/bin/env bash
# Regression: Supabase secret API keys (sb_secret_) must BLOCK even when they
# are not next to a generic "secret"/"key" identifier that gitleaks'
# generic-api-key rule needs. gitleaks 8.30.1 has no sb_secret_ rule (jwt
# only covers legacy HS256 service_role JWTs). Constructs fixture values at
# runtime so this file never contains a contiguous secret key.
set -euo pipefail

POLICY="$(cd "$(dirname "$0")" && pwd)/content-policy.sh"
command -v python3 >/dev/null 2>&1 || { echo "supabase-secret-selftest: python3 required"; exit 2; }
command -v rg >/dev/null 2>&1 || { echo "supabase-secret-selftest: rg required"; exit 2; }

# Opaque key: sb_secret_ + 22-char random + _ + 8-char checksum (base64url).
BODY="$(python3 -c 'import secrets,string; a=string.ascii_letters+string.digits+"-_"; r="".join(secrets.choice(a) for _ in range(22)); c="".join(secrets.choice(a) for _ in range(8)); print(r+"_"+c)')"
P="sb"
U="_"
KIND="secret"
KEY="${P}${U}${KIND}${U}${BODY}"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/prg-sbsecret.XXXXXX")"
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
printf "export const admin = '%s'\n" "$KEY" > "$WORKDIR/bare/src/secrets.ts"
expect_block bare-js-secret "$WORKDIR/bare"

mkdir -p "$WORKDIR/json/src"
printf '{"admin":"%s"}\n' "$KEY" > "$WORKDIR/json/src/cfg.json"
expect_block json-no-keyword "$WORKDIR/json"

mkdir -p "$WORKDIR/assign/src"
printf 'SUPABASE_SECRET_KEY=%s\n' "$KEY" > "$WORKDIR/assign/src/ci.env"
expect_block assign-secret-key "$WORKDIR/assign"

mkdir -p "$WORKDIR/docs"
printf 'Supabase secret keys start with sb_secret_ and replace service_role JWTs.\n' > "$WORKDIR/docs/setup.md"
expect_ok docs-prefix-only "$WORKDIR/docs"

mkdir -p "$WORKDIR/pub/src"
printf "export const anon = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY\n" > "$WORKDIR/pub/src/client.ts"
expect_ok publishable-env-ref "$WORKDIR/pub"

mkdir -p "$WORKDIR/clean/src"
printf "export const admin = process.env.SUPABASE_SECRET_KEY\n" > "$WORKDIR/clean/src/secrets.ts"
expect_ok clean-env-ref "$WORKDIR/clean"

if (( fail > 0 )); then
  echo "supabase-secret-selftest: $fail case(s) failed"
  exit 1
fi
echo "supabase-secret-selftest: all cases passed"
