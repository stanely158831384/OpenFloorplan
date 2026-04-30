#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

for pkg in AppCore DomainServices DataTransport Presentation; do
  printf '\n==> Running tests for %s\n' "$pkg"
  (cd "$ROOT_DIR/Packages/$pkg" && swift test)
done

printf '\nAll package tests passed.\n'
