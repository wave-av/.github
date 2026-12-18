#!/usr/bin/env bash
# Regression: Tavily API keys (tvly-) must BLOCK even as a bare JS literal,
# keyword-less JSON value, or assignment without a generic secret/key/token
# identifier. gitleaks 8.30.1 has no tavily rule; generic-api-key only fires
# when a nearby identifier contains secret/key/token.
# Constructs fixture values at runtime so this file never contains a contiguous
# live-shaped key.
set -euo pipefail

POLICY="$(cd "$(dirname "$0")" && pwd)/content-policy.sh"
command -v python3 >/dev/null 2>&1 || { echo "tavily-key-selftest: python3 required"; exit 2; }
command -v rg >/dev/null 2>&1 || { echo "tavily-key-selftest: rg required"; exit 2; }

# Issued form: tvly-<4>-<5>-<42> (hyphen-segmented). Body is well above a
# 20-character floor so docs tvly-YOUR_API_KEY stays OK.
KEY="$(python3 -c 'import secrets,string
a=string.ascii_letters+string.digits
def r(n):
    while True:
        s="".join(secrets.choice(a) for _ in range(n))
        if not any(b in s.lower() for b in ("example","placeholder","your","dummy","fake","test","sample","redacted","changeme","xxxx","my-")):
            return s
print("tvly-%s-%s-%s" % (r(4), r(5), r(42)))')"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/prg-tvly.XXXXXX")"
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
printf "export const k = '%s'\n" "$KEY" > "$WORKDIR/bare/src/client.ts"
expect_block bare-js "$WORKDIR/bare"

mkdir -p "$WORKDIR/json/src"
printf '{"node":"%s"}\n' "$KEY" > "$WORKDIR/json/src/cfg.json"
expect_block json-no-keyword "$WORKDIR/json"

mkdir -p "$WORKDIR/assign/src"
printf 'TVLY=%s\n' "$KEY" > "$WORKDIR/assign/src/ci.env"
expect_block assign-no-keyword "$WORKDIR/assign"

mkdir -p "$WORKDIR/docs"
printf 'Example: tvly-YOUR_API_KEY\n' > "$WORKDIR/docs/setup.md"
expect_ok docs-prefix-only "$WORKDIR/docs"

mkdir -p "$WORKDIR/clean/src"
printf "export const k = process.env.TAVILY_API_KEY\n" > "$WORKDIR/clean/src/client.ts"
expect_ok clean-env-ref "$WORKDIR/clean"

if (( fail > 0 )); then
  echo "tavily-key-selftest: $fail case(s) failed"
  exit 1
fi
echo "tavily-key-selftest: all cases passed"
