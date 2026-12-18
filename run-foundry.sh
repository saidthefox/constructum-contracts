#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
FOUNDRY_IMAGE="ghcr.io/foundry-rs/foundry@sha256:043752653d5be351c71709091b3db97c4421c907eb40ea294195e7f532aadf46"
FORGE_STD_COMMIT="3b20d60d14b343ee4f908cb8079495c07f5e8981"

fail() { echo "BLOCKED: $*" >&2; exit 1; }

[ -d "$HERE/lib/forge-std/.git" ] || fail "forge-std is absent; run npm run setup"
actual_forge_std="$(git -C "$HERE/lib/forge-std" rev-parse HEAD)"
[ "$actual_forge_std" = "$FORGE_STD_COMMIT" ] \
  || fail "forge-std drift: expected $FORGE_STD_COMMIT, found $actual_forge_std"

exec docker run --rm -u "$(id -u):$(id -g)" \
  -v "$HERE:/work" -w /work \
  --entrypoint forge "$FOUNDRY_IMAGE" "$@"
