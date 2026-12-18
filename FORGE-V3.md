# Forge V3 protocol

Forge V3 makes an external ingot a mechanically verifiable export of an accepted Systema burn.
The EVM does not replay Systema's reducer. Its configured threshold verifiers do that work and
jointly commit a tree of the exact mint claims the replay permits. Operational independence is a
separate property assessed below; the current common-control roles do not acquire it merely by
using different keys. The Ingot contract verifies membership in the committed tree and does not
trust the transaction sender.

## Invariants

1. A V3-eligible `SMELT` fixes its nonzero lowercase EVM recipient before the internal coins burn.
   The burn cannot later pass through Systema's generic compensation path.
2. The canonical SMELT sequence is the ERC-721 token ID and cannot be selected by a relayer.
3. Every claim binds the record genesis, event, amounts, recipient, retained ruleset, manifest,
   bedrock reconstruction, target chain, exact Ingot deployment, and manifest schema.
4. Yield plus dross exactly equals consumed internal base units.
5. A source event hash and token ID can each mint at most once.
6. Checkpoints strictly advance and bind their exact record-head event hash, predecessor head/root,
   verifier configuration, state digest, retained ruleset, and claim root.
7. Checkpoints and verifier rotations require the current threshold. No owner, poster, smelter, or
   relayer possesses an alternate mint path.
8. Once checkpointed, a claim remains executable by anyone. Failure of the normal relayer cannot
   confiscate an already-burned ingot.
9. MOLT has one supply path: the current NFT owner's atomic burn through the bound Ingot contract.
10. Forge and melt are non-reentrant, so a receiver callback cannot collapse both record receipts
    into one ambiguous transaction.

## What the threshold means

A signature is meaningful only if its operator independently performs all of the following:

- obtains the published record from a separately controlled mirror;
- verifies artifact hashes, envelope hashes, signatures, retained rulesets, and the prior public
  anchor;
- replays the reducer and exact coin-lot assay through the proposed sequence;
- derives every eligible SMELT claim from its event, never from operator-supplied calldata;
- computes the same manifest hash, state digest, claim root, and checkpoint predecessor;
- signs only the EIP-712 digest displayed by its own local tool.

Staging intentionally uses one dedicated automated verifier at a 1-of-1 threshold. It tests the
complete deterministic path without pretending that several keys operated by one team are
independent. Production was deployed 1-of-1 and subsequently rotated, under the original policy, to
two separately keyed verifiers at a 2-of-2 threshold (configuration nonce 1). That removes either
key's unilateral checkpoint power and makes loss of either key availability-stopping. It does not,
by itself, prove organizational independence: two keys on one machine, two keys held by one person,
or two processes reading one private database remain one verifier wearing two names. Contract
enforcement proves which keys signed, not how independently their operators obtained and checked
the record.

Verifier replacement is authorized by the existing threshold via `replaceVerifierSet`. If a
threshold becomes permanently unavailable, new checkpoints stop. Existing checkpointed claims and
minted assets remain valid. There is intentionally no unilateral recovery key.

## Claim derivation and tree

`tools/forge-v3-proof.mjs` has no write or broadcast capability. It treats descriptions and public
metadata as untrusted data and reads only the fixed manifest/event fields required by the protocol.

Derive one candidate from a canonical protocol-v2 event and its exact metadata response:

```bash
node tools/forge-v3-proof.mjs claim \
  --event smelt-42.json \
  --metadata ingot-42-metadata.json \
  --expected-bedrock 0x...
```

The enclosing record must already have passed `systema-verify`; the command above proves the event,
recipient, amount, ruleset and manifest agree, not that an arbitrary standalone event is canonical.

Collect independently derived claims into one JSON array, then build the tree after the V3 Ingot
address is known:

```bash
node tools/forge-v3-proof.mjs tree \
  --claims claims.json \
  --record-genesis 0x... \
  --bedrock 0x... \
  --chain-id 480 \
  --ingot 0x...
```

Claims are ordered by SMELT sequence. Leaves use `StandardMerkleTree`-style double-hashed typed
encoding. Child hashes are sorted, and an unpaired final node is promoted.
The output contains the root and the complete `forge(claim, pinSeq, proof)` bundle for every claim.

Construct the checkpoint typed data from independently verified fields:

```bash
node tools/forge-v3-proof.mjs checkpoint --fields checkpoint-fields.json
```

`checkpoint-fields.json` contains `chainId`, `checkpointContract`, `recordGenesisHash`,
`configurationNonce`, `verifierSetHash`, `previousSeq`, `previousRecordHeadHash`,
`previousClaimRoot`, `seq`, `recordHeadHash`, `claimRoot`, `stateDigest`, and `rulesetHash`. Compare
the returned digest with `checkpointDigest(...)` read directly from the deployed contract before
signing.

For a checkpoint, `rulesetHash` is the folded policy in force **after** `recordHeadHash`: the exact
retained artifact authorized to decide the next command. If the record has not yet carried its first
`PROTOCOL_V2_ACTIVE_RULESET` policy fact, this field is the disclosed immutable `63f749…` legacy
fallback. This differs intentionally from an individual claim's `rulesetHash`, which always remains
the source SMELT fact's own `cause.rulesetHash`. At a policy-transition head, the checkpoint therefore
names the newly authorized next-decision artifact while the policy fact itself names the old artifact
that decided it. The Solidity field and EIP-712 type were already opaque `bytes32`; this clarification
changes witness selection semantics, not the contract ABI.

After collecting signatures, recover and place them in the strict order required on chain:

```bash
node tools/forge-v3-proof.mjs order-signatures --input signatures.json
```

The input is `{ "digest": "0x...", "signatures": ["0x...", "0x..."] }`. Duplicate signers are
refused. The analogous `verifier-set --fields ...` command constructs a threshold-governed verifier
rotation message. Its fields include the current checkpoint sequence and claim root, so an
intervening checkpoint invalidates an old rotation authorization. It also includes the current
record-head hash, so the policy ceremony names the exact record position it observed.

## Mechanical witness

`tools/forge-v3-witness.ts` is the fail-closed computation behind the public witness page. It reads
the event JSONL and genesis sidecar directly, verifies the envelope chain and every retained v2
decision, folds the state, rebuilds the complete LIFO coin-lot assay, derives manifests and claims,
checks the deployed contract domain, and emits the exact EIP-712 checkpoint candidate. It has no
private-key input and no broadcast capability.

Before the V3 contracts exist it can still publish a truthful staging status through the replay
boundary:

```bash
SYSTEMA_RELEASE_ID=<sealed-release-id> \
  npm run witness:forge -- --environment staging
```

After deployment, give all four public realm inputs together:

```bash
SYSTEMA_RELEASE_ID=<sealed-release-id> \
  npm run witness:forge -- --environment staging \
  --rpc https://worldchain-sepolia.g.alchemy.com/public \
  --chain-id 4801 \
  --checkpoint 0x... \
  --ingot 0x...
```

The runner requires and records the exact sealed release id. It writes `latest.json` plus an
immutable `<record-seq>.json` full receipt when a claim tree exists. Release topology stores the
receipts at `/var/lib/systema/witness/{staging,prod}` (an earlier host layout kept them elsewhere) and mounts only that tier's output read-only into its
Window. `/witness` shows the computation and `/api/witness/latest` exposes its machine-readable
state. Neither surface can alter or sign the receipt.

Before activating any Forge dial, read every immutable and one-way binding back from the staging
chain rather than trusting deployment console output:

```bash
npm run witness:readback -- \
  --environment staging \
  --rpc https://worldchain-sepolia.g.alchemy.com/public \
  --checkpoint 0x... --molt 0x... --ingot 0x... \
  --verifier 0x... --threshold 1 \
  --record-genesis 0x... --bedrock 0x... \
  --base-uri https://staging.quartermachines.website/api/ingot/manifest/source/ \
  --expect-fresh
```

This checks deployed bytecode, all three realm hashes, the Ingot's checkpoint and MOLT bindings,
MOLT's reciprocal Ingot binding and renounced owner, permanent metadata domain, manifest schema,
the exact verifier-set hash and threshold, and (with `--expect-fresh`) the absence of any prior
checkpoint or MOLT supply. `--output /root-only/path.json` may be used to preserve an immutable
machine-readable read-back receipt.

The release's `tools/ops/forge-v3-witness-run.sh staging` runs this keyless pass under a
single-flight lock and low CPU/I/O priority. The staging lifecycle timer runs two minutes after the
prior invocation becomes inactive; it is not coupled to an hourly record tick, and an overlapping
pass skips instead of competing with the institution. Scheduling the replay grants no checkpoint
authority because this command has no signer or broadcast path.

The staging attestor is a separate command and is deliberately unable to operate on another
environment or chain:

```bash
WITNESS_PRIVATE_KEY=... npm run witness:attest -- \
  --environment staging \
  --rpc https://worldchain-sepolia.g.alchemy.com/public
```

It accepts only a completed local candidate, reconstructs its EIP-712 message, compares the digest
with the contract's own `checkpointDigest`, confirms the signer is the configured 1-of-1 verifier,
simulates before broadcast, waits two confirmations, and reads all four pinned values back. The
public window receives only the resulting immutable receipt; it never receives the key.

After the checkpoint is public, derive wallet-ready calldata for one staging canary without giving
the tool any signing or broadcast capability:

```bash
npm run witness:calldata -- \
  --environment staging \
  --rpc https://worldchain-sepolia.g.alchemy.com/public \
  --event-seq <canonical-smelt-sequence>
```

The command requires the immutable witness candidate and its published attestation, reads all four
checkpoint pins back from Sepolia, confirms the source event is unused, simulates the exact Merkle
proof, and returns the Ingot address plus calldata. Merely generating the calldata does not mint;
sending it from any funded World Chain Sepolia wallet does.

## Deployment ceremony

For the first staging rehearsal, create distinct encrypted deployer and verifier identities with:

```bash
./contracts/create-v3-staging-identities.sh
```

The command prompts locally for encryption passwords and prints only the two public addresses. It
does not use or modify production keys, fund an address, deploy a contract, publish a checkpoint,
or mint an asset. Back up the encrypted keystores and passwords before sending Sepolia gas. The
deployer is disposable after the three-contract suite is read back; the verifier remains the sole
staging checkpoint signer until a threshold-authorized rotation.

`deploy-v3-staging.sh` obtains the record-genesis and bedrock-manifest hashes from the most recent
successful keyless witness receipt. If either value is also supplied in the environment, it must
match that receipt byte-for-byte. This prevents a stale note or transcription error from becoming
an immutable constructor argument.

The staging cutover order is fixed:

1. Deploy and preserve the successful immutable read-back receipt. Do not reuse the predicted
   dry-run addresses; only the broadcast receipt names the deployments.
2. Record `FORGE_RECEIPTS_OPEN=false`, then `FORGE_CHAIN_ID=4801`, the lowercase V3
   `FORGE_INGOT_CONTRACT` and `FORGE_MOLT_CONTRACT`, and finally
   `FORGE_RECEIPTS_OPEN=true`. Closing admission around the contract-pair change prevents a
   half-updated realm from accepting a receipt.
3. Run the keyless witness with the deployed Checkpoint and Ingot addresses. Before any V3 SMELT,
   its truthful state is `waiting_for_claim`.
4. Only after those checks, record the one-way `FORGE_PROOF_V3=true` activation. From that event
   onward, every SMELT must fix a lowercase nonzero `claimTo`; older SMELTs never become V3 claims.
5. The human chooses one housed agent with at least two whole coins, confirms the World Chain
   Sepolia recipient, and performs one staging SMELT. This is the first irreversible gameplay burn
   in the rehearsal and is never performed by a deployment or witness script.
6. Rerun the keyless witness, publish its checkpoint with the dedicated verifier, and use
   `witness:calldata` for that SMELT sequence. Send the returned zero-value transaction from any
   funded Sepolia wallet.
7. After finality, admit the transaction hash through the existing receipt door and confirm the
   ingot is `FORGED`. Melt only as a separate, explicit owner test.

World MiniKit cannot send testnet transactions, so the Sepolia owner test uses the dedicated
encrypted staging recipient rather than pretending that World App signed a transaction it cannot
execute on Sepolia. The House inventory may queue that rehearsal only after the record says
`FORGED`, the live ERC-721 owner equals the precommitted recipient, and all onchain provenance
matches the manifest. The app never receives the key or its password.
After a forged canary is admitted, run:

```bash
./tools/ops/forge-v3-melt-staging.sh <canonical-smelt-sequence>
```

The ceremony is hard-bound to chain 4801 and the read-back-verified staging deployment. It proves
the named token belongs to the registered recipient, simulates the melt, supplies only a small
fixed amount of Sepolia gas from the disposable deployer when necessary, prompts separately for
each encrypted key, then verifies that the NFT no longer has an owner and that the recipient's
MOLT balance increased by exactly `yieldBase * 1e10`. Admit the returned transaction hash through
the same finalized Forge-receipt door; it must enter the record as `INGOT_MELTED`.

### Staging lifecycle automation

Once the manual ceremony has proved the path, the staging host can continuously reconcile the
same protocol without copying transaction hashes. Run this once in a private terminal:

```bash
./tools/ops/forge-v3-enable-staging-automation.sh
```

It validates the existing verifier and deployer passwords against their recorded public addresses,
stores them in separate mode-0600 host files, creates a random internal receipt-bridge token, and
enables `systema-forge-lifecycle-staging.timer`. Passwords are never arguments, logs, application
environment variables, or public witness data. The staging app receives only the random bridge
token; the signer and relayer secrets stay outside its container.

Each lifecycle pass is single-flight and fail-closed. It scans only finalized Ingot events, admits
their fixed-ABI receipts idempotently through the live record-writer process, recovers unrelayed
claims from the latest onchain checkpoint, runs the keyless replay, publishes a checkpoint only
when at least one still-unused claim needs it, and relays only those checkpoint-proven claims. Its
current state is published at `/api/witness/lifecycle`. A restart loses no transaction identity
because finalized receipts are rediscovered from contract logs.

To enable the inventory's staging melt button, validate the already-created disposable recipient
key once in a private terminal:

```bash
./tools/ops/forge-v3-enable-staging-melt.sh
```

This stores its password in a separate mode-0600 host file and creates a non-secret readiness
sentinel. A House still has to make an explicit, two-step-confirmed request for a particular ingot.
The app writes only that public, owner-bound request into a narrow staging spool. On its next pass,
the lifecycle revalidates the request and the contract state, unlocks only the disposable Sepolia
owner, submits `melt(tokenId)`, and removes the request after success. The melt script is
idempotent: a restart after the transaction but before spool cleanup recognizes `MOLT.poured` and
finishes without submitting twice. The finalized event scanner then admits `INGOT_MELTED`
automatically.

This executor is a testnet accommodation, not the mainnet custody design. In production, the
inventory builds the fixed `melt(uint256)` calldata and World MiniKit asks the current owner wallet
to sign it. The Ingot `melt` owner check remains the authority in both modes.

### Production package and historical launch sequence

Mainnet preparation begins with a fresh keyless replay. It derives the record-genesis and bedrock
commitments from the verified production record rather than accepting copied constructor values:

```bash
./tools/ops/forge-v3-witness-run.sh prod
```

Copy `contracts/v3-mainnet-plan.env.example` outside the repository and fill only its public
fields. The verifier addresses must be lowercase, unique, and numerically sorted. The deployer must
be a separate encrypted key and must not appear in the verifier roster. Then source that file and
run the read-only preflight:

```bash
./contracts/deploy-v3-mainnet.sh --check
```

Preflight validates the keyless witness, realm, roster, threshold, encrypted-keystore shape, chain,
and gas without requesting a password or sending a transaction. If the keystore carries its
optional public address, preflight also compares it with the declared deployer; otherwise Foundry
validates the selected sender when the keystore is unlocked. Broadcasting requires the explicit
`--broadcast` mode, `CONFIRM_MAINNET_V3_DEPLOY=deploy-contracts-only`, and a second independent RPC.
Even then, the script can only deploy the three contracts and perform two immutable read-backs. It
has no checkpoint-signing, claim-relay, dial, mint, melt, or Systema record-write path.

The deployment procedure deliberately produced a closed suite. World MiniKit contract
registration, common-control verifier operation, keeper-owned canaries, finalized receipt
admission, and the ordered dial ceremony subsequently occurred, and production is now open.
Production Law 35 was ratified by the keeper on 2026-09-15 (anchored as
`law-35-ratified-2026-09-15`); it governs new decisions only, so the canary SMELT, forge and melt
facts admitted before it keep the rules that admitted them and are neither erased nor backdated.
Independent verifier operation has not occurred: both verifier keys remain under one operator's
control, which Law 35g requires the public surfaces to disclose. `DEPLOYMENTS.md` records the exact
policy and record evidence. Never reuse the disposable staging deployer, staging verifier, or
staging recipient as a production identity.

Production checkpoint publication begins only after the keyless witness has emitted an immutable
candidate containing at least one claim. Every configured verifier must rederive and sign the same
candidate. Under the current 2-of-2 policy, one verifier emits a non-broadcast signature receipt in
its isolated environment; after authenticated transfer, the other supplies that receipt while
opting in to the exact irreversible transaction:

```bash
# verifier B: rederive and emit its one bound cosignature receipt
CONFIRM_PROD_V3_CHECKPOINT=sign-derived-candidate \
  ./tools/ops/forge-v3-attest-prod.sh --signature-only <immutable-candidate-sequence>

# verifier A: rederive, add B's authenticated receipt, and publish the 2-of-2 checkpoint
CONFIRM_PROD_V3_CHECKPOINT=publish-derived-candidate \
  ./tools/ops/forge-v3-attest-prod.sh \
    --signature-file /reviewed/cosignatures/<sequence>-<verifier-b>.json \
    <immutable-candidate-sequence>
```

Each wrapper verifies the completed replay, coin assay, production deployment binding, chain ID,
checkpoint predecessor, its configured verifier identity, and EIP-712 digest before signing. The
publisher rejects missing, duplicate, malformed, wrong-candidate, or non-roster receipts and orders
the complete signature set canonically. Neither mode can create a claim, relay a forge, melt an
ingot, change a Systema dial, or write the Systema record. The first production checkpoint was a
manual ceremony. Later automation is a separate authority and is acceptable only from the
immutable, release-bound execution path described in the operations runbook.

The numbered sequence below is the original launch checklist, retained as historical design
evidence rather than a current instruction or a claim that every independence condition was met.
At the 2026-09-14 review cut, production recorded an open Forge. Its two verifier keys were held in
different execution environments but remained under common operator control, its canaries preceded
production Law 35 ratification (which followed on 2026-09-15), and the live host timers executed
mutable source and emitted witnesses with no sealed release id (sealed releases have bound them
since). The reviewed addresses and dated record evidence
are in `DEPLOYMENTS.md`; the candidate/live authority boundary and rollout gates are in
`../STACK-MANIFEST.md` and `../tools/ops/README.md`.

1. Select independent verifier operators and obtain their dedicated EVM addresses over authenticated
   channels. Sort the addresses numerically and confirm the list separately with each operator.
2. Reproduce all contract and cross-language vectors with `npm test`, `npm run fmt:check`, and
   `npm run lint`.
3. Deploy to World Chain Sepolia with production-shaped but disposable inputs.
4. Have every verifier independently reproduce the same claim root and checkpoint digest.
5. Post the threshold checkpoint through an unprivileged relayer, then forge and melt a test ingot.
6. Prove that altered recipient, amount, event, manifest, deployment, chain, proof, and signature
   each fail; prove a cold restart preserves the Systema receipt state.
7. Obtain a bounded external review of the three V3 contracts and hashing tool. Resolve findings
   before mainnet; changing an immutable deployment means deploying a new version.
8. Deploy mainnet with `BASE_URI` ending in `/api/ingot/manifest/source/`. Verify exact source and
   read every immutable and verifier address back from two independent RPC providers. Register the
   deployed Ingot contract and its `melt(uint256)` entrypoint in the World Developer Portal before
   enabling the MiniKit owner action; an unregistered contract is expected to be rejected.
9. While `FORGE_OPEN` remains closed, record the V3 chain and contract dials with receipt admission
   closed around the change, then record the one-way `FORGE_PROOF_V3=true` activation. A V3 SMELT
   cannot truthfully precede that activation because its recipient must already be part of the
   irreversible source event.
10. Open one bounded production sitting with `FORGE_OPEN=true`, perform exactly one intentional
    keeper-owned SMELT, and immediately record `FORGE_OPEN=false` again. Publish its derived
    checkpoint, relay its proof with `forge-v3-relay-prod.sh`, import the finalized forge receipt,
    perform the separately wallet-signed melt, and import that finalized receipt. Only after the
    complete canary is reviewed should `FORGE_OPEN=true` be recorded as the public opening.
11. Install `forge-v3-enable-prod-witness.sh` in its default keyless `observe` mode. Promote receipt
    admission, proof relay, and checkpoint signing independently with
    `forge-v3-configure-prod-lifecycle.sh`; do not collapse those authorities into an owner-action
    executor. Production now requires both configured verifier keys (2-of-2); each verifier must
    reproduce the evidence independently, and loss of either blocks new checkpoints until a
    threshold-authorized rotation succeeds.

Every mainnet SMELT is final. “Rehearsal,” “experimental,” or “beta” can describe software maturity;
none of those words creates an unmint or restores internally burned coins.
