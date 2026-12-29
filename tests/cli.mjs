import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";

const program = "./zig-out/bin/t3-semver";
const request = ["normalize", "v12"];
const good = JSON.stringify([request]);

function check(args, status, output = "") {
  const run = spawnSync(program, args, { encoding: "utf8", timeout: 10000 });
  assert.ifError(run.error);
  assert.equal(run.status, status, String(args).slice(0, 80));
  assert.equal(run.stdout, output);
  if (status === 2) assert.ok(run.stderr.trim());
  else assert.equal(run.stderr, "");
}

const rejected = [
  [], [good, good], [""], ["{"], ["{}"], ["null"], ["[]"], ["[null]"], ["[[]]"],
  [JSON.stringify([[request[0]]])],
  [JSON.stringify([[...request, "extra"]])],
  [JSON.stringify([[request[0], 123]])],
  [JSON.stringify([[request[0], [65]]])],
  [JSON.stringify([request, ["unknown", "name"]])],
  [JSON.stringify(Array(129).fill(request))],
  [good.padEnd(32769)],
];
for (const args of rejected) check(args, 2);
check([good.padEnd(32768)], 0, JSON.stringify(["v12.0.0"]) + "\n");
check([JSON.stringify(Array(128).fill(request))], 0, JSON.stringify(Array(128).fill("v12.0.0")) + "\n");
console.log(rejected.length + " malformed batches rejected, both size limits accepted");
