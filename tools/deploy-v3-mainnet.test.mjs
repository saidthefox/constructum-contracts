import { spawnSync } from "node:child_process"
import { readFileSync } from "node:fs"
import { resolve } from "node:path"
import { test } from "node:test"
import assert from "node:assert/strict"

const root = resolve(new URL("..", import.meta.url).pathname)
const deployPath = resolve(root, "deploy-v3-mainnet.sh")
const deploy = readFileSync(deployPath, "utf8")

test("requires an explicit mode before any deployment work", () => {
  const result = spawnSync(deployPath, [], { cwd: root, encoding: "utf8", env: { PATH: process.env.PATH ?? "", NODE_ENV: "test" } })
  assert.equal(result.status, 64)
  assert.match(result.stderr, /--check\|--broadcast/)
})

test("binds broadcast to a keyless production witness and two RPC read-backs", () => {
  for (const needle of ['.environment == "prod"', '.phase == "waiting_for_deployment"', "CONFIRM_MAINNET_V3_DEPLOY",
    "SECONDARY_RPC_URL", "--environment prod", "--expect-fresh", "independent RPC read-backs disagree"]) {
    assert.ok(deploy.includes(needle), needle)
  }
})
