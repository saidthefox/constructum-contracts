#!/usr/bin/env bash
# Closed World Chain mainnet V3 deployment ceremony. `--check` is read-only. `--broadcast`
# deploys contracts only and still cannot checkpoint, open the Forge, mint, or melt anything.
set -euo pipefail

ACTION=${1:-}
case "$ACTION" in
  --check|--broadcast) shift ;;
  *) printf 'usage: %s --check|--broadcast\n' "$0" >&2; exit 64 ;;
esac
[ "$#" = 0 ] || { printf 'unexpected argument: %s\n' "$1" >&2; exit 64; }

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
FOUNDRY_IMAGE="ghcr.io/foundry-rs/foundry@sha256:043752653d5be351c71709091b3db97c4421c907eb40ea294195e7f532aadf46"
RPC_URL=${RPC_URL:-https://worldchain-mainnet.g.alchemy.com/public}
SECONDARY_RPC_URL=${SECONDARY_RPC_URL:-}
WITNESS_LATEST_PATH=${WITNESS_LATEST_PATH:-/var/lib/systema/witness/prod/latest.json}
READBACK_PATH=${READBACK_PATH:-/var/lib/systema/witness/prod/deployment-v3.json}
SECONDARY_READBACK_PATH=${SECONDARY_READBACK_PATH:-/var/lib/systema/witness/prod/deployment-v3-secondary.json}

fail() { printf 'BLOCKED: %s\n' "$*" >&2; exit 1; }
required=(BASE_URI VERIFIERS CHECKPOINT_THRESHOLD DEPLOYER_ADDRESS DEPLOYER_KEYSTORE_DIR)
for name in "${required[@]}"; do
  [ -n "${!name:-}" ] || fail "$name is required"
done
[ "$BASE_URI" = "https://systema.quartermachines.website/api/ingot/manifest/source/" ] \
  || fail "BASE_URI must be the permanent production source-sequence route"
[ -r "$WITNESS_LATEST_PATH" ] || fail "the latest keyless production witness receipt is not readable"
jq -e '
  .environment == "prod" and
  .phase == "waiting_for_deployment" and
  .verification.constitutionalRecord == true and
  .verification.stateReplay == true and
  .verification.coinLotAssay == true and
  .verification.deploymentBindings == false
' "$WITNESS_LATEST_PATH" >/dev/null \
  || fail "the production witness has not completed every pre-deployment check"

witness_genesis=$(jq -er '.recordGenesisHash | select(test("^0x[0-9a-f]{64}$"))' "$WITNESS_LATEST_PATH") \
  || fail "the production witness has no canonical record genesis"
witness_bedrock=$(jq -er '.bedrockManifestHash | select(test("^0x[0-9a-f]{64}$"))' "$WITNESS_LATEST_PATH") \
  || fail "the production witness has no canonical bedrock manifest"
if [ -n "${RECORD_GENESIS_HASH:-}" ] && [ "${RECORD_GENESIS_HASH,,}" != "$witness_genesis" ]; then
  fail "RECORD_GENESIS_HASH disagrees with the keyless production witness"
fi
if [ -n "${BEDROCK_MANIFEST_HASH:-}" ] && [ "${BEDROCK_MANIFEST_HASH,,}" != "$witness_bedrock" ]; then
  fail "BEDROCK_MANIFEST_HASH disagrees with the keyless production witness"
fi
RECORD_GENESIS_HASH=$witness_genesis
BEDROCK_MANIFEST_HASH=$witness_bedrock
export RECORD_GENESIS_HASH BEDROCK_MANIFEST_HASH

[[ "$DEPLOYER_ADDRESS" =~ ^0x[0-9a-fA-F]{40}$ ]] || fail "DEPLOYER_ADDRESS must be an EVM address"
deployer_lower=${DEPLOYER_ADDRESS,,}
[[ "$deployer_lower" != 0x0000000000000000000000000000000000000000 ]] || fail "DEPLOYER_ADDRESS cannot be zero"
IFS=',' read -r -a verifier_list <<<"$VERIFIERS"
[ "${#verifier_list[@]}" -ge 1 ] && [ "${#verifier_list[@]}" -le 16 ] \
  || fail "VERIFIERS must contain between 1 and 16 addresses"
previous=""
for verifier in "${verifier_list[@]}"; do
  [[ "$verifier" =~ ^0x[0-9a-f]{40}$ ]] || fail "every verifier must be a lowercase EVM address"
  [[ "$verifier" != 0x0000000000000000000000000000000000000000 ]] || fail "verifier cannot be zero"
  [ "$verifier" != "$deployer_lower" ] || fail "the deployer must not be a checkpoint verifier"
  if [ -n "$previous" ]; then
    [[ "$previous" < "$verifier" ]] || fail "VERIFIERS must be unique and sorted ascending"
  fi
  previous=$verifier
done
[[ "$CHECKPOINT_THRESHOLD" =~ ^([1-9]|1[0-6])$ ]] \
  || fail "CHECKPOINT_THRESHOLD must be a canonical integer between 1 and 16"
[ "$CHECKPOINT_THRESHOLD" -le "${#verifier_list[@]}" ] \
  || fail "CHECKPOINT_THRESHOLD exceeds the verifier count"

[ -d "$DEPLOYER_KEYSTORE_DIR" ] || fail "DEPLOYER_KEYSTORE_DIR is not a directory"
mapfile -t keystore_files < <(find "$DEPLOYER_KEYSTORE_DIR" -maxdepth 1 -type f -printf '%f\n' | sort)
[ "${#keystore_files[@]}" = 1 ] || fail "deployer keystore directory must contain exactly one file"
keystore="$DEPLOYER_KEYSTORE_DIR/${keystore_files[0]}"
jq -e '.version == 3 and ((.crypto // .Crypto) | type == "object")' \
  "$keystore" >/dev/null || fail "deployer keystore is malformed"
# Some Foundry V3 keystores intentionally omit the optional public-address field. Compare it when
# present; otherwise the interactive signer validates the selected sender before broadcast.
keystore_address=$(jq -er '.address? | ascii_downcase | select(test("^[0-9a-f]{40}$"))' "$keystore" 2>/dev/null || true)
if [ -n "$keystore_address" ]; then
  [ "0x$keystore_address" = "$deployer_lower" ] || fail "deployer keystore does not name DEPLOYER_ADDRESS"
fi
[ -d "$(dirname "$READBACK_PATH")" ] || fail "READBACK_PATH parent does not exist"
[ -d "$(dirname "$SECONDARY_READBACK_PATH")" ] || fail "SECONDARY_READBACK_PATH parent does not exist"

chain_id=$(docker run --rm --entrypoint cast "$FOUNDRY_IMAGE" chain-id --rpc-url "$RPC_URL")
[ "$chain_id" = 480 ] || fail "RPC serves chain $chain_id, expected World Chain mainnet 480"
balance=$(docker run --rm --entrypoint cast "$FOUNDRY_IMAGE" balance "$DEPLOYER_ADDRESS" --rpc-url "$RPC_URL")
[ "$balance" != 0 ] || fail "deployer has no gas on chain 480"

printf 'V3 mainnet deployment plan (contracts only; no mint key exists)\n'
printf '  mode: %s\n' "$ACTION"
printf '  deployer: %s\n' "$deployer_lower"
printf '  base URI: %s\n' "$BASE_URI"
printf '  verifiers: %s\n' "$VERIFIERS"
printf '  threshold: %s of %s\n' "$CHECKPOINT_THRESHOLD" "${#verifier_list[@]}"
printf '  record genesis: %s\n' "$RECORD_GENESIS_HASH"
printf '  bedrock manifest: %s\n' "$BEDROCK_MANIFEST_HASH"
printf '  witness head: %s\n' "$(jq -er '.recordHeadSeq' "$WITNESS_LATEST_PATH")"

if [ "$ACTION" = --check ]; then
  printf 'PREPARED: all local and primary-RPC deployment inputs agree; no password was requested and no transaction was sent.\n'
  if [ -z "$SECONDARY_RPC_URL" ]; then
    printf 'NOT ACTIVATABLE: SECONDARY_RPC_URL is still required for the broadcast ceremony.\n'
  fi
  exit 0
fi

[ "${CONFIRM_MAINNET_V3_DEPLOY:-}" = deploy-contracts-only ] \
  || fail "set CONFIRM_MAINNET_V3_DEPLOY=deploy-contracts-only for the explicit broadcast ceremony"
[ -n "$SECONDARY_RPC_URL" ] || fail "SECONDARY_RPC_URL is required before mainnet broadcast"
[ "$SECONDARY_RPC_URL" != "$RPC_URL" ] || fail "primary and secondary RPC URLs must differ"
secondary_chain=$(docker run --rm --entrypoint cast "$FOUNDRY_IMAGE" chain-id --rpc-url "$SECONDARY_RPC_URL")
[ "$secondary_chain" = 480 ] || fail "secondary RPC serves chain $secondary_chain, expected 480"
[ ! -e "$READBACK_PATH" ] || fail "READBACK_PATH already exists; refusing to overwrite a deployment receipt"
[ ! -e "$SECONDARY_READBACK_PATH" ] || fail "secondary read-back already exists; refusing to overwrite it"

echo "Broadcasting only the three immutable V3 contracts and the one-way MOLT binding."
export VERIFIERS CHECKPOINT_THRESHOLD
docker run -it --rm -u "$(id -u):$(id -g)" \
  -v "$HERE:/work" -w /work \
  -v "$DEPLOYER_KEYSTORE_DIR:/keystore:ro" \
  -e BASE_URI -e RECORD_GENESIS_HASH -e BEDROCK_MANIFEST_HASH -e VERIFIERS -e CHECKPOINT_THRESHOLD \
  --entrypoint forge "$FOUNDRY_IMAGE" \
  script script/DeployV3.s.sol --rpc-url "$RPC_URL" \
  --keystore "/keystore/${keystore_files[0]}" --sender "$DEPLOYER_ADDRESS" --broadcast

broadcast="$HERE/broadcast/DeployV3.s.sol/480/run-latest.json"
[ -f "$broadcast" ] || fail "Foundry broadcast receipt is absent"
checkpoint=$(jq -er '.transactions[] | select(.transactionType == "CREATE" and .contractName == "SystemaCheckpointV3") | .contractAddress' "$broadcast")
molt=$(jq -er '.transactions[] | select(.transactionType == "CREATE" and .contractName == "SystemaMoltenV3") | .contractAddress' "$broadcast")
ingot=$(jq -er '.transactions[] | select(.transactionType == "CREATE" and .contractName == "SystemaIngotV3") | .contractAddress' "$broadcast")

readback() {
  local rpc=$1 output=$2
  (
    cd "$ROOT"
    npm run witness:readback -- \
      --environment prod --rpc "$rpc" \
      --checkpoint "$checkpoint" --molt "$molt" --ingot "$ingot" \
      --verifiers "$VERIFIERS" --threshold "$CHECKPOINT_THRESHOLD" \
      --record-genesis "$RECORD_GENESIS_HASH" --bedrock "$BEDROCK_MANIFEST_HASH" \
      --base-uri "$BASE_URI" --expect-fresh --output "$output"
  )
}
readback "$RPC_URL" "$READBACK_PATH"
readback "$SECONDARY_RPC_URL" "$SECONDARY_READBACK_PATH"

primary_identity=$(jq -Sc '{chainId,contracts,realm,verifierPolicy:{verifiers,verifierSetHash,threshold},state}' "$READBACK_PATH")
secondary_identity=$(jq -Sc '{chainId,contracts,realm,verifierPolicy:{verifiers,verifierSetHash,threshold},state}' "$SECONDARY_READBACK_PATH")
[ "$primary_identity" = "$secondary_identity" ] || fail "independent RPC read-backs disagree"

printf 'DEPLOYED CLOSED: both RPCs agree on every immutable and one-way binding.\n'
printf '  primary receipt: %s\n  secondary receipt: %s\n' "$READBACK_PATH" "$SECONDARY_READBACK_PATH"
printf 'No checkpoint, Forge dial, mint, melt, or Systema burn was performed. Source publication, bounded review, MiniKit registration, and a closed canary remain mandatory.\n'
