#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
FORGE_STD_COMMIT="3b20d60d14b343ee4f908cb8079495c07f5e8981"

cd "$HERE"
npm ci --no-fund --no-audit
if [ ! -d lib/forge-std/.git ]; then
  git clone --depth 1 --branch v1.9.6 https://github.com/foundry-rs/forge-std lib/forge-std
fi
actual_forge_std="$(git -C lib/forge-std rev-parse HEAD)"
if [ "$actual_forge_std" != "$FORGE_STD_COMMIT" ]; then
  echo "BLOCKED: forge-std drift: expected $FORGE_STD_COMMIT, found $actual_forge_std" >&2
  exit 1
fi
