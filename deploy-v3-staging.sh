#!/usr/bin/env bash
# World Chain Sepolia V3 deployment. Contracts only: no checkpoint, SMELT, forge, or melt occurs.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
FOUNDRY_IMAGE="ghcr.io/foundry-rs/foundry@sha256:043752653d5be351c71709091b3db97c4421c907eb40ea294195e7f532aadf46"
RPC_URL="${RPC_URL:-https://worldchain-sepolia.g.alchemy.com/public}"
READBACK_PATH="${READBACK_PATH:-/var/lib/systema/witness/staging/deployment-v3.json}"
WITNESS_LATEST_PATH="${WITNESS_LATEST_PATH:-/var/lib/systema/witness/staging/latest.json}"

fail() { echo "BLOCKED: $*" >&2; exit 1; }
required=(BASE_URI VERIFIER_ADDRESS DEPLOYER_ADDRESS DEPLOYER_KEYSTORE_DIR)
for name in "${required[@]}"; do
  [ -n "${!name:-}" ] || fail "$name is required"
done
[ -r "$WITNESS_LATEST_PATH" ] || fail "the latest keyless witness receipt is not readable"
jq -e '
  .environment == "staging" and
  .phase == "waiting_for_deployment" and
  .verification.constitutionalRecord == true and
  .verification.stateReplay == true and
  .verification.coinLotAssay == true
' "$WITNESS_LATEST_PATH" >/dev/null || fail "the latest staging witness has not completed every pre-deployment check"
witness_genesis=$(jq -er '.recordGenesisHash' "$WITNESS_LATEST_PATH")
witness_bedrock=$(jq -er '.bedrockManifestHash' "$WITNESS_LATEST_PATH")
if [ -n "${RECORD_GENESIS_HASH:-}" ] && [ "${RECORD_GENESIS_HASH,,}" != "${witness_genesis,,}" ]; then
  fail "RECORD_GENESIS_HASH disagrees with the keyless witness"
fi
if [ -n "${BEDROCK_MANIFEST_HASH:-}" ] && [ "${BEDROCK_MANIFEST_HASH,,}" != "${witness_bedrock,,}" ]; then
  fail "BEDROCK_MANIFEST_HASH disagrees with the keyless witness"
fi
RECORD_GENESIS_HASH="$witness_genesis"
BEDROCK_MANIFEST_HASH="$witness_bedrock"
# These values are derived inside this script rather than inherited from its
# caller. Export them so Docker's `-e NAME` form can pass them to Foundry.
export RECORD_GENESIS_HASH BEDROCK_MANIFEST_HASH
[ "$BASE_URI" = "https://staging.quartermachines.website/api/ingot/manifest/source/" ] \
  || fail "BASE_URI must be the permanent staging source-sequence route"
[[ "$RECORD_GENESIS_HASH" =~ ^0x[0-9a-f]{64}$ ]] || fail "RECORD_GENESIS_HASH must be lowercase bytes32"
[[ "$BEDROCK_MANIFEST_HASH" =~ ^0x[0-9a-f]{64}$ ]] || fail "BEDROCK_MANIFEST_HASH must be lowercase bytes32"
[[ "$VERIFIER_ADDRESS" =~ ^0x[0-9a-fA-F]{40}$ ]] || fail "VERIFIER_ADDRESS must be an EVM address"
[[ "$DEPLOYER_ADDRESS" =~ ^0x[0-9a-fA-F]{40}$ ]] || fail "DEPLOYER_ADDRESS must be an EVM address"
[ "${VERIFIER_ADDRESS,,}" != "${DEPLOYER_ADDRESS,,}" ] \
  || fail "the staging verifier must use a dedicated key, not the one-time deployer"
[ -d "$DEPLOYER_KEYSTORE_DIR" ] || fail "DEPLOYER_KEYSTORE_DIR is not a directory"
[ -d "$(dirname "$READBACK_PATH")" ] || fail "READBACK_PATH parent does not exist"
[ ! -e "$READBACK_PATH" ] || fail "READBACK_PATH already exists; refusing to overwrite a deployment receipt"

chain_id=$(docker run --rm --entrypoint cast "$FOUNDRY_IMAGE" chain-id --rpc-url "$RPC_URL")
[ "$chain_id" = "4801" ] || fail "RPC serves chain $chain_id, expected World Chain Sepolia 4801"
deployer_balance=$(docker run --rm --entrypoint cast "$FOUNDRY_IMAGE" balance "$DEPLOYER_ADDRESS" --rpc-url "$RPC_URL")
[ "$deployer_balance" != "0" ] || fail "deployer has no staging gas"
verifier_balance=$(docker run --rm --entrypoint cast "$FOUNDRY_IMAGE" balance "$VERIFIER_ADDRESS" --rpc-url "$RPC_URL")
[ "$verifier_balance" != "0" ] || fail "the dedicated verifier has no staging gas for checkpoints"

mapfile -t keystore_files < <(find "$DEPLOYER_KEYSTORE_DIR" -maxdepth 1 -type f -printf '%f\n' | sort)
[ "${#keystore_files[@]}" = "1" ] || fail "deployer keystore directory must contain exactly one file"

export VERIFIERS="$VERIFIER_ADDRESS"
export CHECKPOINT_THRESHOLD=1

echo "V3 staging deployment (one explicit automated verifier; no mint key exists)"
echo "  deployer: $DEPLOYER_ADDRESS"
echo "  verifier: $VERIFIERS"
echo "  threshold: $CHECKPOINT_THRESHOLD"
echo "  base URI: $BASE_URI"
echo "  record genesis: $RECORD_GENESIS_HASH"
echo "  bedrock manifest: $BEDROCK_MANIFEST_HASH"

docker run -it --rm -u "$(id -u):$(id -g)" \
  -v "$HERE:/work" -w /work \
  -v "$DEPLOYER_KEYSTORE_DIR:/keystore:ro" \
  -e BASE_URI -e RECORD_GENESIS_HASH -e BEDROCK_MANIFEST_HASH -e VERIFIERS -e CHECKPOINT_THRESHOLD \
  --entrypoint forge "$FOUNDRY_IMAGE" \
  script script/DeployV3.s.sol --rpc-url "$RPC_URL" \
  --keystore "/keystore/${keystore_files[0]}" --sender "$DEPLOYER_ADDRESS" --broadcast

broadcast="$HERE/broadcast/DeployV3.s.sol/4801/run-latest.json"
[ -f "$broadcast" ] || fail "Foundry broadcast receipt is absent"
checkpoint=$(jq -er '.transactions[] | select(.transactionType == "CREATE" and .contractName == "SystemaCheckpointV3") | .contractAddress' "$broadcast")
molt=$(jq -er '.transactions[] | select(.transactionType == "CREATE" and .contractName == "SystemaMoltenV3") | .contractAddress' "$broadcast")
ingot=$(jq -er '.transactions[] | select(.transactionType == "CREATE" and .contractName == "SystemaIngotV3") | .contractAddress' "$broadcast")

(
  cd "$HERE/.."
  npm run witness:readback -- \
    --environment staging --rpc "$RPC_URL" \
    --checkpoint "$checkpoint" --molt "$molt" --ingot "$ingot" \
    --verifier "$VERIFIER_ADDRESS" --threshold 1 \
    --record-genesis "$RECORD_GENESIS_HASH" --bedrock "$BEDROCK_MANIFEST_HASH" \
    --base-uri "$BASE_URI" --expect-fresh --output "$READBACK_PATH"
)

echo "Staging contracts broadcast and every immutable binding read back successfully."
echo "Read-back receipt: $READBACK_PATH"
echo "Verify source and run the keyless witness before any checkpoint or FORGE_PROOF_V3 activation."
echo "This script performed no checkpoint, mint, melt, or Systema burn."
