// Differential test: Zig t3-semver CLI against the upstream TypeScript reference.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { resolve } from "node:path";
import { isDeepStrictEqual } from "node:util";
import * as reference from "./reference.ts";

const CLI = resolve("zig-out/bin/t3-semver");
const MAX_REQUESTS = 128;
const MAX_BYTES = 32768;
const QUOTAS = { normalize: 2000, parse: 3000, compare: 5000, satisfies: 5000 };
const OPERATIONS = {
  normalize: reference.normalizeSemverVersion,
  parse: reference.parseSemver,
  compare: reference.compareSemverVersions,
  satisfies: reference.satisfiesSemverRange,
};
// The JSON round trip maps NaN and Infinity to null, as the CLI must.
const evaluate = ([op, ...args]) => JSON.parse(JSON.stringify(OPERATIONS[op](...args)));

assert.equal(new Intl.Collator().resolvedOptions().locale, "en-US", "run with LC_ALL=en_US.UTF-8");

const cases = Object.fromEntries(Object.keys(QUOTAS).map((op) => [op, new Map()]));
const add = (...request) => cases[request[0]].set(JSON.stringify(request), request);
const anchor = (op, rows) => rows.forEach(([args, value]) => {
  assert.deepEqual(evaluate([op, ...args]), value, `reference anchor ${op} ${JSON.stringify(args)}`);
  add(op, ...args);
});
const parsed = (major, minor, patch, ...prerelease) => ({ major, minor, patch, prerelease });

// Anchors: upstream cases first, then hand-derived edge cases. These also check the reference.
const HUGE = "9".repeat(400);
const NODE_RANGE = "^22.16 || ^23.11 || >=24.10";
anchor("normalize", [
  [["20"], "20.0.0"], [["v18"], "v18.0.0"], [["20-rc.1"], "20.0.0-rc.1"],
  [[""], ""], [["-rc"], "-rc"], [[" 1 . 2 "], "1.2.0"], [["1..2"], "1.2.0"],
  [["1.2.3-"], "1.2.3"], [["1.2.3-a-b"], "1.2.3-a"], [["1.2.3.4-x"], "1.2.3.4-x"],
]);
anchor("parse", [
  [["20"], parsed(20, 0, 0)], [["v1.2.3"], parsed(1, 2, 3)], [["1.2.3-.."], parsed(1, 2, 3)],
  [["1.2.3- a . . b"], parsed(1, 2, 3, "a", "b")], [["vv1.2.3"], null], [["v 1.2.3"], null],
  [["V1.2.3"], null], [[HUGE], null],
]);
anchor("compare", [
  [["20", "9"], 11], [["18", "18.0.0"], 0], [["2.1.111-beta.1", "2.1.111"], -1],
  [["1.0.0-2", "1.0.0-10"], -8], [["1.0.0-1", "1.0.0-a"], -1], [["1.0.0-a", "1.0.0-a.0"], -1],
  [["1.0.0-rc-1", "1.0.0-rc-2"], 0], [["1.2.3-..", "1.2.3"], 0], [["1.0.0-a", "1.0.0-B"], -1],
  [["1.0.0-a", "1.0.0-A"], -1], [["1.0.0-e\u0301.2", "1.0.0-\u00e9.1"], 1], [["a", "B"], -1],
  [["1.2.3", "latest"], -1], [["1.0.0-9007199254740993", "1.0.0-9007199254740992"], 0],
  [[`1.0.0-${HUGE}`, "1.0.0-1"], null], [[`1.0.0-${HUGE}`, `1.0.0-${HUGE}`], null],
]);
anchor("satisfies", [
  [["22.16.0", NODE_RANGE], true], [["23.11.1", NODE_RANGE], true], [["24.10.0", NODE_RANGE], true],
  [["22.15.9", NODE_RANGE], false], [["23.10.9", NODE_RANGE], false], [["24.9.9", NODE_RANGE], false],
  [["24.9.0", ">=24.0 <24.10"], true], [["24.10.0", ">=24.0 <24.10"], false],
  [["0.2.3", "^0.2.3"], true], [["0.2.9", "^0.2.3"], true], [["0.3.0", "^0.2.3"], false],
  [["0.5.0", "^0.2.3"], false], [["0.0.3", "^0.0.3"], true], [["0.0.4", "^0.0.3"], false],
  [["24.10.0", ">=24.10"], true], [["24.9.9", ">=24.10"], false], [["0.1.0", "^0"], false],
  [["1.2.3-a-b", "=1.2.3"], true], [["1.2.3+b", "1.2.3"], false], [["1.2.3", "> 1.2"], false],
  [["1.2.3", ""], false], [["1.2.3", "||1.2.3"], true], [["1.2.3", "1.2.3-rc"], false],
  [["1.2.3", "^v1"], true], [[`${HUGE}.0.0`, `^${HUGE}`], true],
]);

// Whitespace: everything JavaScript trims, then three lookalikes it does not.
const SPACES = [..."\t\n\v\f\r \u00a0\u1680\u2000\u200a\u2028\u2029\u202f\u205f\u3000\ufeff"];
for (const s of SPACES) add("compare", `${s}1.2.3${s}`, "1.2.4");
for (const s of [...SPACES, "\u0085", "\u180e", "\u200b"]) {
  const inputs = [`${s}1.2.3${s}`, `1${s}.${s}2`, `1.2.3-${s}a${s}.${s}b`, `v${s}1.2.3`, `1${s}2`];
  for (const input of inputs) for (const op of ["normalize", "parse"]) add(op, input);
  add("satisfies", `${s}1.2.3${s}`, "1.2.3");
  for (const range of [`>=1.2${s}<2`, `${s}1.2.3${s}||${s}9`]) add("satisfies", "1.2.3", range);
}

const ODD = ["", "-", "--", ".", "...", "v", "vv1", "V1", "1.2.3.4", "1.x", "+1", "1e3", "0x10", "1_000",
  "\u0661.2.3", "1.2.3+build", "1,2", "-1.2.3", "1.-2.3", "1.2.3--a", "=1.2.3", "01.002.0003",
  "1.2.3-\u{1F680}", "1.2.3\0"];
for (const text of ODD) {
  for (const op of ["normalize", "parse"]) add(op, text);
  for (const args of [[text, ">=0"], ["1.2.3", text], ["1.2.3", `^${text}`]]) add("satisfies", ...args);
}

const NUMBERS = ["0", "007", "9007199254740991", "9007199254740992", "9007199254740993", "18446744073709551616",
  "123456789012345678901234567890", `1${"0".repeat(21)}`, "9".repeat(308), "9".repeat(309), HUGE];
for (const a of NUMBERS) {
  for (const input of [`${a}.0.1`, `0.${a}`, `0.0.${a}-${a}`]) for (const op of ["normalize", "parse"]) add(op, input);
  for (const b of NUMBERS) {
    for (const prefix of ["", "1.0.0-"]) add("compare", prefix + a, prefix + b);
    for (const operator of [">=", "^"]) add("satisfies", `${a}.0.0`, operator + b);
  }
}

const ORDERED = ["", "1", "v1", "V1", "-1", "1.0.1", "1.1", "2", "1.x", "1.2.3.4", "abc", "ABC", "latest", "1.0.0-",
  ...["0", "1", "01", "10", "1a", "a", "A", "b", "B", "a.1", "a.b", "a1", "a10", "a b", "_", "e", "\u00e9", "e\u0301", "f"]
    .map((prerelease) => `1.0.0-${prerelease}`)];
for (const left of ORDERED) for (const right of ORDERED) add("compare", left, right);

const OPERATORS = ["", "=", "^", ">", ">=", "<", "<="];
for (const version of "0 0.0.3 0.0.4 0.2.2 0.2.3 0.2.9 0.3.0 1.0.0 1.2 1.2.3 2.0.0".split(" "))
  for (const operator of OPERATORS)
    for (const target of "0 0.0 0.0.3 0.2 0.2.3 1 1.2.3 2.0.0".split(" ")) add("satisfies", version, operator + target);

// One request that fills the argument limit exactly.
add("normalize", "x".repeat(MAX_BYTES - JSON.stringify([["normalize", ""]]).length));

// Seeded generation (mulberry32) fills each operation to its quota with unique requests.
let state = 0x5e3de4;
const random = () => {
  state = (state + 0x6d2b79f5) | 0;
  let t = Math.imul(state ^ (state >>> 15), 1 | state);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 2 ** 32;
};
const int = (limit) => Math.floor(random() * limit);
const pick = (list) => list[int(list.length)];
const many = (min, max, make) => Array.from({ length: min + int(max - min + 1) }, make);
const number = () => (int(8) ? String(int(4)) : pick(["00", "010", "99", "4294967296", "9007199254740993"]));
const core = () => many(1, int(12) ? 3 : 5, number).join(".");
const identifier = () => pick(["alpha", "Alpha", "beta", "rc", "RC", "x1", "x10", "0", "1", "2", "11", "007", "a_b", "", " a ", "\u00e9"]);
const mutate = (text, at = int(text.length + 1)) =>
  int(6) ? text : text.slice(0, at) + pick([..." .-v+x~|"]) + text.slice(at);
const version = (base = core()) => {
  const suffix = int(2) ? `-${many(1, 3, identifier).join(".")}${pick(["", "", "-tail", "-"])}` : "";
  return mutate(pick(["", "", "", " ", "\t"]) + pick(["", "", "", "v"]) + base + suffix + pick(["", "", " ", "\n"]));
};
const comparator = () => pick(OPERATORS) + pick(["", "", "", "v"]) + core();
const group = () => many(int(10) ? 1 : 0, 3, comparator).join(pick([" ", " ", "  ", "\t"]));
const GENERATORS = {
  normalize: () => [version()],
  parse: () => [version()],
  compare: (base = core()) => [version(base), version(int(3) ? base : core())],
  satisfies: () => [int(3) ? core() : version(), mutate(many(1, 3, group).join(pick(["||", " || "])))],
};
for (const [op, quota] of Object.entries(QUOTAS)) {
  assert(cases[op].size <= quota, `${op} fixed cases exceed the quota`);
  while (cases[op].size < quota) add(op, ...GENERATORS[op]());
}

// Shuffle so batches mix operations and expose ordering bugs.
const requests = Object.values(cases).flatMap((entries) => [...entries.values()]);
for (let i = requests.length - 1; i > 0; i -= 1) {
  const j = int(i + 1);
  [requests[i], requests[j]] = [requests[j], requests[i]];
}

function* batches() {
  let [batch, bytes] = [[], 2];
  for (const request of requests) {
    const size = Buffer.byteLength(JSON.stringify(request));
    if (batch.length === MAX_REQUESTS || bytes + size > MAX_BYTES) {
      yield batch;
      [batch, bytes] = [[], 2];
    }
    batch.push(request);
    bytes += size + 1;
  }
  yield batch;
}

function findFailure(batch) {
  const child = spawnSync(CLI, [JSON.stringify(batch)],
    { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL", maxBuffer: 4 << 20 });
  let problem = child.error?.message;
  if (!problem && child.status !== 0) problem = `exit ${child.status}, signal ${child.signal}: ${child.stderr}`;
  let results;
  try {
    if (!problem) results = JSON.parse(child.stdout);
  } catch (error) {
    problem = `${error.message}; stdout: ${child.stdout.slice(0, 500)}`;
  }
  if (!problem && results?.length !== batch.length) problem = `expected ${batch.length} results, got ${results?.length}`;
  if (!problem) {
    const index = batch.findIndex((request, i) => !isDeepStrictEqual(results[i], evaluate(request)));
    return index < 0 ? null : { request: batch[index], expected: evaluate(batch[index]), actual: results[index], index };
  }
  // A broken batch hides its cause, so replay its requests one at a time.
  if (batch.length > 1) for (const request of batch) {
    const failure = findFailure([request]);
    if (failure) return failure;
  }
  return { problem, requests: batch, expected: batch.map(evaluate) };
}

const counts = Object.fromEntries(Object.keys(QUOTAS).map((op) => [op, 0]));
let failure = null;
for (const batch of batches()) {
  failure = findFailure(batch);
  if (failure) break;
  for (const [op] of batch) counts[op] += 1;
}
if (failure) {
  console.error(`FAIL on Node ${process.version}, ICU ${process.versions.icu}\n${JSON.stringify(failure, null, 2)}`);
  process.exitCode = 1;
} else {
  assert.deepEqual(counts, QUOTAS);
  console.log(`PASS ${requests.length} comparisons on Node ${process.version}: ${JSON.stringify(counts)}`);
}
