# T3 version helpers for Zig

Check a provider version, normalize a label or compare prereleases using
[T3's version rules](https://github.com/smithersai/t3code/blob/7434e4a745eb8b909aee6764d48bc51d79f9451e/packages/shared/src/semver.ts).
The portable Zig library has no dependencies outside the standard library.
The example command uses ICU for the locale-dependent part of comparison.

## Check a provider

Start in an empty directory on x86-64 Linux with Bash, Git, Zig 0.17.1
and ICU development headers and libraries (`libicu-dev` on Debian).

```bash
git clone https://github.com/smithersai/t3tools-semver-zig.git
cd t3tools-semver-zig
zig build
tool=./zig-out/bin/t3-semver
sample='[["normalize","v20"],["satisfies","22.16.0","^22.16 || >=24.10"]]'
"$tool" "$sample"
```

Expect exit 0 and the following JSON line.

```json
["v20.0.0",true]
```

Try `"$tool" '[]'` and expect exit 2, empty standard output and
`InvalidBatchLength` on standard error. Rerun `"$tool" "$sample"`
to recover. Supply one JSON array of 1 to 128 requests up to 32,768
UTF-8 bytes in total. All arguments inside a request are strings.
A malformed request rejects the batch. An invalid version in a valid
request follows the rules below.

## Use the library

Create a disposable sibling project in the same shell.

```bash
cd ..
mkdir reader
cd reader
zig init
```

Insert the following line in the reader's `build.zig.zon` inside
`.dependencies`.

```zig
.versions = .{ .path = "../t3tools-semver-zig" },
```

Immediately after the declaration of `exe` in the reader's `build.zig`,
add these lines.

```zig
const dep = b.dependency("versions", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("versions", dep.module("t3_semver"));
```

Replace the reader's `src/main.zig` with this program.

```zig
const std = @import("std");
const versions = @import("versions");

pub fn main(init: std.process.Init) !void {
    const allowed = try versions.satisfies("0.2.9", "^0.2.3");
    const out = std.Io.File.stdout();
    try out.writeStreamingAll(init.io, if (allowed) "allowed\n" else "blocked\n");
}
```

Run `zig build run`. The output is `allowed`. Change just `0.2.9`
to `0.3.0` and run again to see `blocked`. Restore `0.2.9` and
repeat to get `allowed` again. Return with `cd ../t3tools-semver-zig`
and remove the disposable reader when finished.

## Choose the matching operation

| Request | Zig API | Behavior |
|---|---|---|
| `["normalize",raw]` | `normalize(allocator, raw)` | Drop empty core components and trim each remaining one. Pad a nonempty short version to three parts. Keep only the first hyphen suffix. Free the returned string. |
| `["parse",raw]` | `parse(allocator, raw)` | Return null on an invalid core. Strip one lowercase v. Return major, minor, patch and a prerelease list. Keep the input alive and call `version.deinit(allocator)` after use. |
| `["compare",left,right]` | `compare(allocator, left, right, collate)` | Return the arithmetic difference for unequal numeric components. Releases sort after prereleases. Compare original strings if either fails to parse. |
| `["satisfies",raw,range]` | `satisfies(raw, range)` | Return a boolean without allocation. Compare numeric components only, allowing an ASCII prerelease suffix on the version. |

For example, `1..2` parses like `1.2.0` but fails the range grammar.
`1.0.0-rc.1` comes before `1` in a comparison and satisfies `=1`.
The range grammar recognizes `^`, `>=`, `>`, `<=`, `<`, `=`
and bare equality. Comparators in one group are separated by whitespace.
Join alternatives with two vertical bars. An operator must touch its target.
A caret fixes the first nonzero component and everything before it.
A target of `^0` accepts only the all-zero core. Tildes, wildcards,
build metadata and prerelease targets fail. Keep the existing resolver
for general npm ranges.

All functions reject malformed UTF-8 with `InvalidUtf8`. Numbers use
JavaScript-style double precision. Large decimal components may round to
the same number. A non-finite core fails parsing. Very long numeric
prerelease identifiers can produce a non-finite comparison, encoded as
JSON null. Check for this before using the result to sort.

The [collation callback](src/root.zig) supplies the equivalent of
`String.localeCompare`. The command uses [en-US ICU](src/collate.c).
Pin the locale and compare your actual identifiers when changing ICU
versions. The [native tests](src/tests.zig) also show a byte-order
callback for consumers with that explicit policy. The T3 SSH bootstrap
sends a stringified JavaScript function to Node. Keep that transport
in place until both endpoints support another format.

## Verify and clean up

From the library directory, expect 11 tests per mode.

```bash
zig fmt --check build.zig build.zig.zon src
zig build test --summary all
zig build test -Doptimize=ReleaseSafe --summary all
```

For the comparison use Node 24.22.2 with en-US collation, curl, sha256sum
and network access to GitHub. The download is checked against the pinned
digest before use.

```bash
zig build
bash tests/fetch.sh
LC_ALL=en_US.UTF-8 bash tests/compare.sh
```

Expect 16 malformed batches rejected, both size limits accepted and
15,000 comparisons covering normalization, parsing, comparison and
ranges. CI repeats the comparison on Node 26.15.1.

To remove generated files from this clone, run
`rm -rf .zig-cache zig-out zig-pkg tests/reference.ts`. Run `zig build`
again to restore the command.

[Release notes](CHANGELOG.md) · [MIT license](LICENSE)
