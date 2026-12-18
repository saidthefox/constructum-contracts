# Systema contracts

**Names.** This repository is `constructum-contracts`, one of the `constructum-*` repositories of Systema Constructum (the
application is `constructum`). It was developed privately as `systema-contracts` and started here afresh on 2026-12-14
with one commit; a commit id older than that day, where a document cites one, belongs to that private history
and cannot be looked up here. Running pieces keep their `systema-*` names: containers, images, services and
package names.

This directory contains three generations. The deployed `SystemaIngot`, `SystemaMolten`, and
`SystemaCheckpoint` contracts are **v1 museum contracts**: their production pair is dormant and
must not be opened for the event-sourced economy. V2 proved the event-native manifest and receipt
path on World Chain Sepolia but retained one trusted hot smelter. V3 removes that mint key: a
threshold-approved claim root plus a Merkle inclusion proof is the only mint authority. **V3 is the
live suite**: it was deployed on World Chain mainnet (chain 480) on 2026-09-11 and is the Forge
production runs. Of the v1 trio, the Ingot and Molten pair is dormant, while the v1
`SystemaCheckpoint` is still the address the record's daily checkpoint job posts to
(`DEPLOYMENTS.md` has every address and its status).

The contract source and supporting tools are available under the repository's
[MIT License](LICENSE). Their npm package remains `private` only to prevent accidental registry
publication; that packaging guard does not narrow the license grant.

The keyless proof library the application witness ships, `forge-v3-proof.mjs`, lives in the
application repository at `contracts/tools/forge-v3-proof.mjs`, because the release image and the
Mac witness install copy it from there; this repository does not carry a second copy.

Deployment addresses and their exact status live in [DEPLOYMENTS.md](DEPLOYMENTS.md).
The complete V3 protocol and operational ceremony live in [FORGE-V3.md](FORGE-V3.md).

## V3 proof boundary

`SystemaCheckpointV3` accepts an append only when the configured verifier threshold signs its
EIP-712 digest, including the exact record-head event hash. A verifier-set change requires the same
current threshold; there is no contract owner or recovery key. Each verifier is expected to obtain
the public record independently, replay its retained rulesets, verify coin-lot conservation, and
derive an identical claim tree.

`SystemaIngotV3` has no owner and no smelter. Anyone may call `forge()` with a typed claim and an
OpenZeppelin-compatible Merkle proof into a recorded V3 claim root. The canonical SMELT sequence is
the token ID. The leaf binds the record genesis, event sequence/hash, recipient, manifest/ruleset,
consumed/yield/dross amounts, chain ID, exact Ingot deployment, bedrock reconstruction, and manifest
schema. A proof is therefore useless in another realm or deployment and cannot be redirected.

`SystemaMoltenV3` deliberately inherits V2's minimal supply law unchanged. It binds once to the V3
Ingot and renounces ownership; only an NFT owner's atomic `melt()` can produce MOLT. Forge and melt
are non-reentrant so a receiver callback cannot combine both record transitions in one transaction.

The app-side one-way dial `FORGE_PROOF_V3` makes future SMELT events require a lowercase nonzero
`claimTo` address before coins burn. Historical V2 casts remain replayable but do not silently gain
a V3 recipient commitment.

## V2 boundary

`SystemaCheckpointV2` anchors one specific event record. Its immutable
`recordGenesisHash` is the hash of that kingdom's `GENESIS` event at sequence 0—not the mutable
log head and not the genesis-state sidecar hash. Pins are addressed directly by event sequence,
without v1's `1_000_000 + seq` compatibility offset.

`SystemaIngotV2` mints a token only after a v2 checkpoint at or after its `SMELT` event. The token
stores the event sequence and hash, ruleset hash, canonical manifest hash, exact consumed/yield/
dross base units, pin sequence and digest, bedrock migration-manifest hash, and a realm-separated
source ID. Token serials, event sequences, and event hashes are each single-use forever.

`SystemaMoltenV2` has one supply door: the irreversibly bound Ingot contract during `melt()`.
Systema coins have 8 decimal base units and MOLT has 18, so one internal base unit becomes `1e10`
MOLT atoms. The deployment binds MOLT once and renounces its otherwise powerless ownership.

The on-chain contract does not prove that an event hash is included in a pin; an ordinary EVM
contract cannot cheaply replay the Systema reducer. The public manifest, event log, retained
ruleset, and standalone verifier provide that proof. The hot smelter is therefore an attester with
a tightly bounded capability, not a source of truth: a leak can submit false-but-well-shaped
claims, but cannot bypass realm/pin/amount/duplicate constraints or mint MOLT directly.

## V2 custody and closed-state rules

- **Keeper — cold.** Owns Ingot and Checkpoint, rotates the hot roles through two-step ownership,
  and cannot renounce while a leaked hot role might need revocation.
- **Smelter — hot.** May call `smelt()` only. The cold keeper has no implicit mint bypass.
  `smelter = 0` visibly closes the NFT mint path.
- **Poster — hot.** May append monotonically increasing pins only. The cold keeper has no implicit
  posting bypass. `poster = 0` visibly closes checkpointing.
- **MOLT — no administrator after deployment.** Only the bound Ingot can pour, atomically with an
  owner-initiated NFT burn.

The base metadata route is permanent. Its availability is a convenience; the stored SHA-256
manifest commitment remains authoritative if the host disappears.

## Reproducible setup and checks

OpenZeppelin is locked to `5.6.1`, forge-std to commit
`3b20d60d14b343ee4f908cb8079495c07f5e8981`, and the Foundry container to an image digest.

```bash
npm run setup
npm test
npm run fmt:check
npm run lint
```

`run-foundry.sh` refuses to run if forge-std drifts. macOS `._*` resource forks are not Solidity
sources and should be removed before running Forge on a shared Mac/Linux volume.

## V2 deployment (history)

V2 was rehearsed on World Chain Sepolia in August 2026 and never went to mainnet. This section is
kept as the record of that rehearsal; nothing below is a current procedure, and the staging realm
its example names was retired on 2026-09-14.

`script/DeployV2.s.sol` requires:

- `BASE_URI` — permanent manifest route ending in `/`;
- `RECORD_GENESIS_HASH` — `0x` plus the sequence-0 event hash;
- `BEDROCK_MANIFEST_HASH` — `0x` plus the canonical migration-manifest SHA-256;
- optional `POSTER` — the hot checkpoint address.

It deploys a dormant realm-bound trio, binds MOLT, renounces MOLT ownership, and leaves the
smelter unset. Always simulate against the intended RPC before `--broadcast`, verify the chain ID,
and use a credential dedicated to that network. The existing production `.env` must never be
repurposed for a staging deployment.

Before a mint, derive a fresh v2 pin locally with `tools/checkpoint-digest.ts` (in the application
repository, not this one), post that exact
sequence/digest to `CheckpointV2`, then turn public metadata into typed inputs with:

```bash
node tools/ingot-v2-calldata.mjs \
  --serial 11 \
  --metadata https://staging.quartermachines.website/api/ingot/manifest/11 \
  --pin /path/to/locally-derived-v2-pin.json \
  --expected-bedrock 0x21bb3651d49037d899bc380acdb0fe7517c96dd7646f7bd91fa979ff6e9671b3
```

The extractor treats all public game prose as untrusted data, validates only the fixed manifest
schema and hashes, checks exact amount conservation and pin coverage, and emits JSON—not a shell
command. A human should compare those fields with the on-chain getters after minting.

## V3 deployment

`script/DeployV3.s.sol` requires the V2 realm inputs plus a numerically ascending comma-separated
`VERIFIERS` list and `CHECKPOINT_THRESHOLD`. It deploys the complete suite with no mint key and no
MOLT administrator. A deployment must not claim independent verification unless independently
controlled operators have reproduced the same local rehearsal root and reviewed the inputs out of
band. The current production 2-of-2 keys remain under common operator control; their exact policy
and limits are recorded in `DEPLOYMENTS.md` and `FORGE-V3.md`.

Use `tools/forge-v3-proof.mjs` (in the application repository, under `contracts/tools/`; this
repository does not carry it) to derive claims from canonical SMELT events, build deterministic
claim trees and proofs, construct checkpoint/verifier-set EIP-712 messages, and order collected
signatures. The tool never accepts a private key and never broadcasts.

From the application repository's root (the script is its, not this package's), set
`SYSTEMA_RELEASE_ID` to the exact sealed release id, then run
`npm run witness:forge -- --environment <realm>`. This performs the whole
read/verify/replay/assay/derive sequence and publishes a keyless receipt for the witness page. It
also never signs or broadcasts; the dedicated verifier key consumes only that exact candidate in
the separate attestation step.

The staging realm was retired on 2026-09-14, so the staging steps in the rest of this section are
history, kept for a rebuilt realm. `deploy-v3-staging.sh` is hard-bound to chain 4801, the permanent staging metadata route, one
explicit verifier, and a deployer key distinct from that verifier. It deploys contracts only.
After the keyless witness produces a candidate, `./tools/ops/forge-v3-attest-staging.sh` prompts
locally for the encrypted verifier-keystore password, then re-derives and compares the typed digest, simulates the call, posts the
1-of-1 staging checkpoint, reads every pin field back, and publishes a separate immutable
attestation receipt. The wrapper never places the password or private key in shell history; the
underlying tool accepts the key only in its process environment and never writes it into a public
artifact.
