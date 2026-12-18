#!/usr/bin/env bash
# World Chain MAINNET deploy — dormant mode. Run interactively: prompts for the
# cold keeper keystore passphrase; nothing secret touches disk or transcripts.
#
# What it deploys: SystemaMolten + SystemaIngot (bound pair) + SystemaCheckpoint,
# keeper = the keystore identity, poster = the hot cron key, smelter = UNSET —
# the mint path stays closed until the keeper deliberately opens it.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"
. ./.env   # BASE_URI, POSTER_ADDRESS

RPC=https://worldchain-mainnet.g.alchemy.com/public
KEYSTORE_DIR="$HOME/.systema-keeper"
KEEPER=0xDbC6ff16b9e256d75141dde4f3e9c28CC26e1052

fail() { echo "BLOCKED: $*" >&2; exit 1; }

[ -n "$(ls -A "$KEYSTORE_DIR" 2>/dev/null)" ] || fail "no keystore in $KEYSTORE_DIR"
[ "$(docker run --rm --entrypoint cast ghcr.io/foundry-rs/foundry:stable chain-id --rpc-url $RPC)" = "480" ] \
  || fail "RPC did not answer chain-id 480 (World Chain mainnet)"
BAL=$(docker run --rm --entrypoint cast ghcr.io/foundry-rs/foundry:stable balance $KEEPER --rpc-url $RPC)
[ "$BAL" != "0" ] || fail "keeper $KEEPER holds no gas on chain 480 — fund it first"

echo "Deploying DORMANT to World Chain mainnet (chain 480)"
echo "  keeper:  $KEEPER (balance $BAL wei)"
echo "  poster:  $POSTER_ADDRESS"
echo "  baseURI: $BASE_URI"
echo "  smelter: unset — token economy provably at zero until the keeper opens it"
echo

KS_FILE=$(ls "$KEYSTORE_DIR" | head -1)
docker run -it --rm -u $(id -u):$(id -g) \
  -v "$HERE":/work -w /work \
  -v "$KEYSTORE_DIR":/keystore:ro \
  -e BASE_URI="$BASE_URI" -e POSTER="$POSTER_ADDRESS" \
  --entrypoint forge ghcr.io/foundry-rs/foundry:stable \
  script script/Deploy.s.sol --rpc-url $RPC \
  --keystore /keystore/"$KS_FILE" --sender $KEEPER --broadcast

echo
echo "Next: paste the three addresses back to Claude to (1) verify source on the"
echo "explorer, (2) cut the checkpoint cron over to mainnet, (3) record in DEPLOYMENTS.md."
