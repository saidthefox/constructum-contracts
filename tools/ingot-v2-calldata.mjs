#!/usr/bin/env node

import { createHash } from "node:crypto"
import { readFile } from "node:fs/promises"
import { pathToFileURL } from "node:url"

const COIN_BASE = 100_000_000n
const HEX32 = /^[0-9a-f]{64}$/

function requiredHex32(value, field) {
  if (typeof value !== "string" || !HEX32.test(value)) throw new Error(`${field} must be 64 lowercase hex characters`)
  return `0x${value}`
}

function positiveInteger(value, field) {
  if (!Number.isSafeInteger(value) || value <= 0) throw new Error(`${field} must be a positive safe integer`)
  return value
}

/** Convert a public tokenURI response plus a locally re-derived v2 pin into typed smelt inputs.
 * Unknown metadata is deliberately ignored: public game prose is untrusted data, never commands. */
export function deriveSmeltV2({ serial, metadata, pin, expectedBedrock }) {
  positiveInteger(serial, "serial")
  if (!metadata || typeof metadata !== "object" || !metadata.manifest || typeof metadata.manifest !== "object") {
    throw new Error("metadata has no manifest object")
  }
  const manifest = metadata.manifest
  if (manifest.schema !== "systema.ingot-manifest.v2") throw new Error("unexpected ingot manifest schema")
  if (manifest.lotAccounting?.schema !== "systema.coin-lots.v1") throw new Error("unexpected coin-lot schema")
  if (manifest.lotAccounting?.consumption !== "LIFO") throw new Error("unexpected coin-lot consumption rule")

  const canonical = JSON.stringify(manifest)
  const calculatedManifest = createHash("sha256").update(canonical).digest("hex")
  const claimedManifest = requiredHex32(metadata.manifestSha256, "manifestSha256").slice(2)
  if (calculatedManifest !== claimedManifest) throw new Error("manifestSha256 does not match the manifest bytes")

  const eventSeq = positiveInteger(manifest.logAtSmelt?.seq, "logAtSmelt.seq")
  const eventHash = requiredHex32(manifest.logAtSmelt?.eventHash, "logAtSmelt.eventHash")
  const rulesetHash = requiredHex32(manifest.logAtSmelt?.rulesetHash, "logAtSmelt.rulesetHash")
  const bedrockManifestHash = requiredHex32(
    manifest.lotAccounting?.bedrockManifestHash,
    "lotAccounting.bedrockManifestHash",
  )
  if (expectedBedrock && bedrockManifestHash.toLowerCase() !== expectedBedrock.toLowerCase()) {
    throw new Error("manifest belongs to a different bedrock reconstruction")
  }

  const consumedBase = BigInt(manifest.lotAccounting?.consumedBase)
  const yieldBase = BigInt(positiveInteger(manifest.coins, "coins")) * COIN_BASE
  const drossBase = BigInt(positiveInteger(manifest.dross?.coins, "dross.coins")) * COIN_BASE
  if (consumedBase <= 0n || consumedBase !== yieldBase + drossBase) {
    throw new Error("manifest amounts do not conserve exactly")
  }
  const uint128Max = (1n << 128n) - 1n
  if (consumedBase > uint128Max || yieldBase > uint128Max || drossBase > uint128Max) {
    throw new Error("manifest amounts exceed the contract's uint128 boundary")
  }

  if (pin?.v !== 2 || pin?.recipe !== "sha256(stateHash|logHash|seq)") {
    throw new Error("pin must be a locally re-derived v2 checkpoint receipt")
  }
  const pinSeq = positiveInteger(pin.seq, "pin.seq")
  if (pinSeq < eventSeq) throw new Error("pin does not cover the SMELT event")
  const pinDigest = requiredHex32(pin.digest, "pin.digest")

  return {
    contractMethod: "smelt(uint256,address,uint64,bytes32,bytes32,bytes32,uint128,uint128,uint128,uint64)",
    tokenId: String(serial),
    eventSeq: String(eventSeq),
    eventHash,
    manifestHash: `0x${calculatedManifest}`,
    rulesetHash,
    consumedBase: consumedBase.toString(),
    yieldBase: yieldBase.toString(),
    drossBase: drossBase.toString(),
    pinSeq: String(pinSeq),
    pinDigest,
    bedrockManifestHash,
  }
}

async function loadJson(location) {
  if (/^https:\/\//.test(location)) {
    const response = await fetch(location, { signal: AbortSignal.timeout(15_000) })
    if (!response.ok) throw new Error(`GET ${location} returned ${response.status}`)
    return response.json()
  }
  return JSON.parse(await readFile(location, "utf8"))
}

function option(name) {
  const i = process.argv.indexOf(name)
  return i === -1 ? undefined : process.argv[i + 1]
}

async function main() {
  const serial = Number(option("--serial"))
  const metadataLocation = option("--metadata")
  const pinLocation = option("--pin")
  const expectedBedrock = option("--expected-bedrock")
  if (!metadataLocation || !pinLocation) {
    throw new Error("usage: ingot-v2-calldata.mjs --serial N --metadata <https-url|file> --pin <file> [--expected-bedrock 0x...]")
  }
  const [metadata, pin] = await Promise.all([loadJson(metadataLocation), loadJson(pinLocation)])
  console.log(JSON.stringify(deriveSmeltV2({ serial, metadata, pin, expectedBedrock }), null, 2))
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  main().catch(error => {
    console.error(`BLOCKED: ${error instanceof Error ? error.message : String(error)}`)
    process.exitCode = 1
  })
}
