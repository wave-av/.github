#!/usr/bin/env bash
# Regression: Postgres/Supabase connection strings with an embedded password
# must BLOCK even as a bare JS literal, keyword-less JSON value, or
# DATABASE_URL= assignment. gitleaks 8.30.1 has no postgres-url rule;
# generic-api-key does not fire on DATABASE_URL (no secret/key/token token).
# Constructs fixture values at runtime so this file never contains a contiguous
# live-shaped URL.
set -euo pipefail

POLICY="$(cd "$(dirname "$0")" && pwd)/content-policy.sh"
command -v python3 >/dev/null 2>&1 || { echo "postgres-url-selftest: python3 required"; exit 2; }
command -v rg >/dev/null 2>&1 || { echo "postgres-url-selftest: rg required"; exit 2; }

# Opaque password: 24 chars, above the 16-char body floor.
PASS="$(python3 -c 'import secrets,string
a=string.ascii_letters+string.digits
print("".join(secrets.choice(a) for _ in range(24)))')"
URL="postgresql://postgres:${PASS}@db.abcdefghijklmnopqrst.supabase.co:5432/postgres"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/prg-pgurl.XXXXXX")"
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
printf "export const url = '%s'\n" "$URL" > "$WORKDIR/bare/src/db.ts"
expect_block bare-js "$WORKDIR/bare"

mkdir -p "$WORKDIR/json/src"
printf '{"node":"%s"}\n' "$URL" > "$WORKDIR/json/src/cfg.json"
expect_block json-no-keyword "$WORKDIR/json"

mkdir -p "$WORKDIR/assign/src"
printf 'DATABASE_URL=%s\n' "$URL" > "$WORKDIR/assign/src/ci.env"
expect_block assign-database-url "$WORKDIR/assign"

mkdir -p "$WORKDIR/docs"
printf 'Example: postgresql://user:password@localhost:5432/db\n' > "$WORKDIR/docs/setup.md"
expect_ok docs-placeholder-password "$WORKDIR/docs"

mkdir -p "$WORKDIR/clean/src"
printf "export const url = process.env.DATABASE_URL\n" > "$WORKDIR/clean/src/db.ts"
expect_ok clean-env-ref "$WORKDIR/clean"

if (( fail > 0 )); then
  echo "postgres-url-selftest: $fail case(s) failed"
  exit 1
fi
echo "postgres-url-selftest: all cases passed"
