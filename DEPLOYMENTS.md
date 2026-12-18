# Deployments

## V3 — deployed and open; Law 35 ratified 2026-09-15; verifiers under common control

“Active” here describes deployed contracts and recorded Forge dials/receipts. Production Law 35 was
ratified by the keeper on 2026-09-15 and anchored in the record as `law-35-ratified-2026-09-15`; it
governs new decisions only, and the canary SMELTs, forges and melts of 2026-09-11 to 12 that came
before it remain facts it does not claim to have governed (the lawbook's ratification note). Since
then production has run sealed releases: the witness and lifecycle publish a `releaseId`. The two
production verifier roles are still **not** independently governed: both keys are under one
operator's control, and Law 35g requires the public surfaces to say so.

### World Chain mainnet (chain 480)

The permissionless proof-gated V3 suite was deployed closed on 2026-09-11. All five deployment and
one-way binding transactions succeeded in block 34,904,840. Independent immutable read-backs through
Alchemy and dRPC agree on every contract, realm commitment, verifier-policy field, binding, metadata
value, and initial state. The exact deployed source is committed at
`19ff070f8aa60183cc4e5af643834c1bc88fa063`; Sourcify reports an exact match for all three contracts.

- **SystemaCheckpointV3**: `0x16f8849d5a251ece38fb14da18cdca25aa87e381`
  (deployment transaction `0xa641e208dcc19dd8aec959f4ad4940e207d3b7c21c32457b8c15c648cf014c5c`)
- **SystemaMoltenV3**: `0x39704c8126f9f0c1334c4e980222555f0eade93e`
  (deployment transaction `0x05721f8558dc6cfa5c34e09d8e157c4154a9df11c4c27099555a1e0991e86a64`) —
  bound once to the V3 Ingot, owner renounced, supply 0
- **SystemaIngotV3**: `0xcbe9d8ff52792e1a09e9b8448a343b0082adeca0`
  (deployment transaction `0x64e27aec0eec4c6087e1bcdeb6ae9848c0182e5822e2f4324268c101d96873a3`)
- MOLT binding transaction:
  `0x897ea4c88c0a15d9f7482d96d3139dc6fa22095732fa0f2b9fb24f3225733889`
- MOLT ownership-renunciation transaction:
  `0xf985832521b7873e1f75b4c0fa5b59b7ddef29f80f81caa219309e785db73562`
- verifiers: `0x161cc4fd1f0631842a3f202c279cff6a5743f8ed` and
  `0x9d904bfc513ba0067a6cdd5235077a250576f039`; threshold 2 of 2;
  configuration nonce 1. The original 1-of-1 policy was rotated by transaction
  `0x75f34fdb37639db25321032a94a87815a4cfc4d4d0d213d2ffd15ba7c67643ee`
  at block 34,919,843.
- record realm:
  `1a5bbf1d05ba66b8852ef746654a907428f6ad29a7ad8ccb018bd7df17b52a0b`
- production bedrock manifest:
  `b4adfeef4c3e70c8b74d80af399e6e40abf95fa9a60fd96055db8785bad97d3f`
- baseURI: `https://systema.quartermachines.website/api/ingot/manifest/source/`

The durable primary and secondary deployment receipts are `deployment-v3.json` and
`deployment-v3-secondary.json` in the production witness directory, and the rotation receipt is
`verifier-policy-1.json` beside them. Release installations keep witness state in
`/var/lib/systema/witness/prod`. The first post-deployment witness at record head
10,406 preceded activation. The closed canary completed and `FORGE_OPEN=true` was recorded again at
sequence 10,861. At the 2026-09-14T00:44Z read-only cut (record sequence 11,506), two production
SMELTs had each been checkpointed, forged, melted, and admitted back as finalized record receipts;
no `PROTOCOL_V2_ACTIVE_RULESET` fact existed. The production checkpoint contract read-back on
2026-09-13 reported configuration nonce 1, two verifier roles/keys, threshold 2, and latest sequence
10,864. These facts supersede the original deployment-time closed/1-of-1 state, but both roles
remain under common operator control and are not organizationally independent. The live witness at
that dated cut still reported `releaseId: null`; the sealed releases installed since bind it (at
2026-12-14 21:53 UTC the public witness and lifecycle reported release
`055a74efdc7f17a51df0dd1cbb9361866d4a16cde3cc66cffad4f42facac471d`, policy `full`; the id changes
with each app release).

### World Chain Sepolia (chain 4801)

The permissionless proof-gated V3 suite was deployed to World Chain Sepolia (chain 4801) on
2026-09-09. All five deployment transactions succeeded at blocks 34,223,992–34,223,993, and an
independent immutable read-back plus full keyless replay passed. The exact deployed source is
committed at `1463134020d24f5cc0235a3169c56d33697db2a5`. Sourcify reports exact creation and
runtime matches for all three contracts, and the World Chain Sepolia explorer reports each one as
fully verified with solc `0.8.24` and optimization disabled. The distinct mainnet V3 deployment is
documented above.

- **SystemaCheckpointV3**: `0xca39c95be94aa3fdd1135e4d8f688329e6e887d5`
  (`0xfe17f1259ef055c4c933c3bb09dccaf10988d78d30ec997eba063fefb5837f8f`)
- **SystemaMoltenV3**: `0xb48a6c3fb830938614e91d5dd454e5b3de0c605c`
  (`0xd564f54b046e4b172ecb26b7bd261b0981c2d7890dd508c0f2d17460b76b30fc`) — bound
  once to the V3 Ingot, owner renounced, supply 0
- **SystemaIngotV3**: `0x40e6df6ac49e095de879a1a8c4c282edceac66be`
  (`0x88b7b1f971e53bbb15b0e20a1c51a882639a76e7312fe781f5620976d397de0a`)
- MOLT binding transaction:
  `0xb1b6063cbb9011ba9ba283a53944704c1bc5b4e88e84e1a8b3f0577d53d52b2c`
- MOLT ownership-renunciation transaction:
  `0x9fb2ae023a58970d503d7268a66d30e8e854f190a25010155fdd7b60a4fee75c`
- verifier: `0xd3010e34d1cedb30385e9a02207f199298f5630b`; threshold 1 of 1;
  configuration nonce 0
- record realm:
  `8e6464aee7a9f9a0219618e41ac1f95574fe65657d50f3d9aca6d4672787f3c7`
- staging bedrock manifest:
  `21bb3651d49037d899bc380acdb0fe7517c96dd7646f7bd91fa979ff6e9671b3`
- baseURI: `https://staging.quartermachines.website/api/ingot/manifest/source/`

The durable deployment read-back is `deployment-v3.json` in the staging witness directory;
release installations use `/var/lib/systema/witness/staging`. The first
deployment-aware mechanical witness completed at staging record head 133,175 before V3 activation.
Staging was a 1-of-1 operational rehearsal, and it was never closed: at the
2026-09-14T00:44Z read-only cut (record sequence 133,290), the V3 record contained ten SMELTs, eight
finalized forge receipts, and two finalized melt receipts, with no
`PROTOCOL_V2_ACTIVE_RULESET` fact. Those testnet acts are disposable as assets, but their staging
record history remains append-only. The witness was still working on that cut and also predated
release-id binding; neither condition is a green release rehearsal. The staging realm was retired
on 2026-09-14 and its record archived; this deployment is history, not a live rehearsal.

## World Chain Sepolia (chain 4801) — EVENT-NATIVE V2 REHEARSAL, 2026-08-28

Deployed from committed source `9c9128225fcf63a7464da36420403c4033036b70`. All three
contracts are exact-match verified by Sourcify.

- **SystemaCheckpointV2**: `0x8b0e3A11a8A780270460bD803aCae6Bb9c310EAa`
- **SystemaMoltenV2**: `0x97197F23F5d89A09fCB77F4831BB0FA54183A98B` — bound once,
  owner renounced, supply 0
- **SystemaIngotV2**: `0xe64e9Aed7b2a34d46c4f51dBdd4047500dAa870D` — smelter returned
  to `0x0` after rehearsal
- record realm (staging sequence-0 event):
  `8e6464aee7a9f9a0219618e41ac1f95574fe65657d50f3d9aca6d4672787f3c7`
- staging bedrock manifest:
  `21bb3651d49037d899bc380acdb0fe7517c96dd7646f7bd91fa979ff6e9671b3`
- baseURI: `https://staging.quartermachines.website/api/ingot/manifest/`

The exercise pinned locally re-derived staging state at seq 114,699, then minted the real app
manifest #11. Every stored provenance field was read back and matched the app manifest: SMELT seq
114,160, event/ruleset/manifest hashes, `200000000 = 100000000 + 100000000` base units, and the
covering pin digest. Token #11 is held by the throwaway hot test wallet. It was deliberately not
melted: there is not yet an event-law receipt for observing an external mint/melt, so doing that
would make the app's projected `status` claim more than its own record knows.

The machine-readable addresses, transaction hashes, pin recipe, and comparison values are in
[`rehearsals/world-sepolia-v2-2026-08-28.json`](rehearsals/world-sepolia-v2-2026-08-28.json).
This deployment is disposable and is not authority for production.

## World Chain MAINNET (chain 480) — DORMANT, 2026-07-27

Deployed by the cold keeper `0xDbC6ff16b9e256d75141dde4f3e9c28CC26e1052` (encrypted
keystore; passphrase only in the keeper's password manager). All three sources
verified on the explorer.

- **SystemaMolten**: `0x9B52611EcFBfc5deD00c0A0CcE12449E67Be8566` — supply 0
- **SystemaIngot**: `0x9500A20422d1b1515Ce77aAFa516BaD8031582f5` — bound pair; **smelter = 0x0 (dormant)**
- **SystemaCheckpoint**: `0x0EFa83693F6c64683B6E4a601BfB6dcfb6BCc720` — poster `0x5Dd53bdEAD16981e3C69ef2aA544d60748592689` (hot, daily cron)
- baseURI: `https://systema.quartermachines.website/api/ingot/manifest/` (permanent)

The legacy pair remains dormant because its on-chain `smelter` is `address(0)`, so it has no
application mint path. This is independent of the current record's `FORGE_OPEN=true`: that dial
opens the active V3 application mechanism described above and does not reactivate the museum pair.
Only a new cold-key transaction could change the legacy contract's smelter, and no release plan
does so.

Explorer: https://worldchain-mainnet.explorer.alchemy.com/

## World Chain Sepolia (chain 4801) — atomic trio, 2026-07-27

Throwaway keeper `0x09413581e9d7F87669fAEea6CE261EC9c241aD72` (testnet-only key,
never to hold real value; lives in the gitignored `.env`).

- **SystemaMolten**: `0x75A2be0659599f0E414fF85B94451a2D3C49Ce72`
- **SystemaIngot**: `0x4e99273E684340F93bBb9867088450941929dE8C` (bound pair — melt pours atomically)
- **SystemaCheckpoint**: `0x7e474b2f2aC379f49c12731F373d977513d873Fa`
- baseURI: `https://staging.quartermachines.website/api/ingot/manifest/`

Exercised on-chain:

| act | result |
|---|---|
| smelt #1 (real staging manifest `ecb4e795…`, 2 coins) | success |
| melt #1 | ONE tx `0x3fc61bb1…507f4cd6`: Melted + 721 burn + 20 mint (2e18) + Poured |
| keeper direct `pourOnMelt` | reverted ("ingot only") — keeper cannot mint MOLT |
| checkpoint(9529, `96b43325…`) | success — the real prod systema-chain head (docket-2026-07-27) is pinned on a public chain |

Explorer: https://worldchain-sepolia.explorer.alchemy.com/

## Superseded (same network, first dry run, non-atomic pair)

- SystemaIngot `0x8A10b1b2A4efb20C0689dA2cf037Cfc80E4F56De`, SystemaMolten
  `0x59830D38c37D8E098DDa22f143d4CC5c6A5BfA35` — keeper-poured design, replaced
  by the bound pair above. Disposable, no holders.

The legacy mainnet pair above remains gated and dormant. The active production path is the V3 suite
at the top of this document. All testnet addresses are disposable.
