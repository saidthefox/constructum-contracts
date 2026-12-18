import assert from "node:assert/strict"
import { createHash } from "node:crypto"
import test from "node:test"
import { deriveSmeltV2 } from "./ingot-v2-calldata.mjs"

const manifest = {
  schema: "systema.ingot-manifest.v2",
  coins: 1,
  dross: { coins: 1 },
  logAtSmelt: {
    seq: 114160,
    eventHash: "4e48c9b9c8ce2164c1a578b1121a8e432538662b2490a4fd06da518ee32baa92",
    rulesetHash: "507cad2ef7c810411d7efdf6282c1bf69fe8e724f16af52f6492cd52ffb6db1a",
  },
  lotAccounting: {
    schema: "systema.coin-lots.v1",
    consumption: "LIFO",
    consumedBase: "200000000",
    bedrockManifestHash: "21bb3651d49037d899bc380acdb0fe7517c96dd7646f7bd91fa979ff6e9671b3",
  },
}
const digest = value => createHash("sha256").update(value).digest("hex")
const metadata = { manifest, manifestSha256: digest(JSON.stringify(manifest)) }
const pin = {
  v: 2,
  recipe: "sha256(stateHash|logHash|seq)",
  seq: 114699,
  digest: "71be5798cd69c0be26b132a7aa9adb62887da2109127122abb2390ce0b0bba58",
}

test("derives exact typed contract inputs", () => {
  const output = deriveSmeltV2({
    serial: 11,
    metadata,
    pin,
    expectedBedrock: `0x${manifest.lotAccounting.bedrockManifestHash}`,
  })
  assert.equal(output.tokenId, "11")
  assert.equal(output.eventSeq, "114160")
  assert.equal(output.consumedBase, "200000000")
  assert.equal(output.yieldBase, "100000000")
  assert.equal(output.drossBase, "100000000")
  assert.equal(output.pinSeq, "114699")
})

test("fails closed on public metadata tampering", () => {
  const tampered = structuredClone(metadata)
  tampered.manifest.coins = 2
  assert.throws(() => deriveSmeltV2({ serial: 11, metadata: tampered, pin }), /manifestSha256/)
})

test("refuses a pin behind the event or from the legacy recipe", () => {
  assert.throws(() => deriveSmeltV2({ serial: 11, metadata, pin: { ...pin, seq: 1 } }), /does not cover/)
  assert.throws(() => deriveSmeltV2({ serial: 11, metadata, pin: { ...pin, v: 1 } }), /v2 checkpoint/)
})

test("refuses bedrock or conservation drift", () => {
  assert.throws(
    () => deriveSmeltV2({ serial: 11, metadata, pin, expectedBedrock: `0x${"f".repeat(64)}` }),
    /different bedrock/,
  )
  const malformed = structuredClone(manifest)
  malformed.lotAccounting.consumedBase = "1"
  const malformedMetadata = { manifest: malformed, manifestSha256: digest(JSON.stringify(malformed)) }
  assert.throws(() => deriveSmeltV2({ serial: 11, metadata: malformedMetadata, pin }), /do not conserve/)
})
