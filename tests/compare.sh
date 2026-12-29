#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
echo "3894a207bad645208d63c88be0afdd25eb205aee5426b12e601e5a99ab1ab96a  tests/reference.ts" | sha256sum -c -
node tests/cli.mjs
LC_ALL=en_US.UTF-8 node tests/oracle.mjs
