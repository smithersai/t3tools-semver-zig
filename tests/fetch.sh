#!/usr/bin/env bash
# The reference is needed only for the comparison. Never run it before verification.
set -euo pipefail
cd "$(dirname "$0")"
rev=7434e4a745eb8b909aee6764d48bc51d79f9451e
hash=3894a207bad645208d63c88be0afdd25eb205aee5426b12e601e5a99ab1ab96a
tmp=$(mktemp ./source.XXXXXXXX)
trap 'rm -f "$tmp"' EXIT
curl -fsSL --retry 3 --max-time 60 "https://raw.githubusercontent.com/smithersai/t3code/$rev/packages/shared/src/semver.ts" -o "$tmp"
echo "$hash  $tmp" | sha256sum -c -
mv "$tmp" reference.ts
