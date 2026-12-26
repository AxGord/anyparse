# anyparse

[![npm](https://img.shields.io/npm/v/anyparse-cli)](https://www.npmjs.com/package/anyparse-cli) [![haxelib](https://badgen.net/haxelib/v/anyparse)](https://lib.haxe.org/p/anyparse/) [![CI](https://github.com/AxGord/anyparse/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/AxGord/anyparse/actions/workflows/ci.yml) [![Haxe 4.3.4+](https://img.shields.io/badge/Haxe-4.3.4%2B-EA8220)](https://haxe.org) [![License: MIT](https://img.shields.io/badge/license-MIT-blue)](https://github.com/AxGord/anyparse/blob/main/LICENSE)

**Structural tooling for source code: query, refactor, format and lint through typed ASTs, not text.**

[User guide](https://github.com/AxGord/anyparse/blob/main/docs/guide/README.md) · [Lint rules](https://github.com/AxGord/anyparse/blob/main/docs/lint-rules.md) · [Roadmap](https://github.com/AxGord/anyparse/blob/main/docs/roadmap.md)

anyparse parses source into a typed AST and builds tools on top of it:

- **`apq`** — a command-line tool that finds code by its *shape* and edits it with
  scope-correct, re-parse-validated operations. Everything outside the edited span
  stays byte-for-byte intact.
- **A formatter and a linter** — one writer formats the tree it parsed; lint rules
  report findings and fix the mechanical ones in place.
- **A grammar platform** — describe a format or a language as Haxe types with metadata,
  and a macro generates a specialized parser, writer and tree transform for it.

The tools are safe to drive from scripts and coding agents: every command takes stable
addresses (`--select 'FnMember:area'`, `--match 'a * $b'`, or `line:col`), prints JSON
on request, and refuses a rewrite that does not re-parse rather than writing it.

## What it can do

The examples below use one file, `Sample.hx`:

```haxe
class Sample {
	public function area(width:Int, height:Int):Int {
		var total = width * height;
		if (total == 0) {
			return 0;
		} else {
			return total;
		}
	}
}
```

### Find code by structure

```sh
$ apq search '$a * $b' Sample.hx          # every multiplication, operands captured
Sample.hx:
  3:15: match (a=width, b=height)

$ apq refs total Sample.hx                # declarations, reads and writes, scope-resolved
Sample.hx:
  3:3: [decl] total
  4:7: [read] total -> 3:3
  7:11: [read] total -> 3:3
```

Also: type uses (`uses`), change impact of a type (`blast`), every mention of a name
(`mentions`), string and comment text (`lit`), `#if` branches under a define (`cond`),
an approximate call graph (`callers`, `callees`, `reach`). → [Querying](https://github.com/AxGord/anyparse/blob/main/docs/guide/query.md)

### Refactor with scope awareness

```sh
$ apq rename Sample.hx --select 'FnMember:area >> VarStmt:total' prod --write
$ apq change-sig Sample.hx --select 'FnMember:area' 1,0 --write   # reorder params + in-file call sites
```

Rename (in a file or across a project), inline, extract variable / method / constant /
interface / superclass, move a type or a member, pull up / push down, safe delete,
encapsulate a field, introduce a parameter object. → [Refactoring](https://github.com/AxGord/anyparse/blob/main/docs/guide/refactoring.md)

### Edit at an AST address

```sh
$ apq patch Sample.hx --select 'FnMember:area' --write - <<'EOF'
return total;
====
return total * 2;
EOF
```

Insert, replace and remove members, statements, imports, metadata and doc comments; each
edit is re-emitted through the writer and checked before it is written. The same ops edit
JSON files in place, keeping their layout. → [Editing](https://github.com/AxGord/anyparse/blob/main/docs/guide/editing.md)

### Format

```sh
$ apq fmt src/ --list        # files that drift from canonical form
$ apq fmt src/ --write       # rewrite them
```

Reads the project's `hxformat.json`. A file whose comment would be lost is left untouched
and reported. → [Formatting](https://github.com/AxGord/anyparse/blob/main/docs/guide/formatting.md) · [hxformat.json values](https://github.com/AxGord/anyparse/blob/main/docs/haxe-format-config.md)

### Lint and fix

```sh
$ apq lint Sample.hx --all
Sample.hx:
  1:1: [info] public type 'Sample' has no doc comment (doc-coverage)
  3:3: [info] local 'total' is never reassigned; use final (prefer-final)
  6:10: [info] this else is redundant — the if branch always exits (redundant-else-after-return)

$ apq lint Sample.hx --fix
```

```haxe
class Sample {
	public function area(width:Int, height:Int):Int {
		final total = width * height;
		return total == 0 ? 0 : total;
	}
}
```

Close to two hundred rules: unused code, imports, null flow, redundant casts and
conditions, loop and branch simplifications, naming, member order, documentation,
thread-context analysis. Configured per directory with `apq.json`; can use the Haxe
compiler as an oracle that checks every risky fix before keeping it.
→ [Lint](https://github.com/AxGord/anyparse/blob/main/docs/guide/lint.md) · [Rules](https://github.com/AxGord/anyparse/blob/main/docs/lint-rules.md) · [Configuration](https://github.com/AxGord/anyparse/blob/main/docs/guide/lint-config.md)

### Describe a grammar, get a parser and a writer

```haxe
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws
enum JValue {
	@:lit('null') JNull;
	@:lit('true', 'false') JBool(v:Bool);
	JNumber(v:JNumberLit);
	JString(v:JStringLit);
	@:lead('[') @:trail(']') @:sep(',', tailRelax) JArray(items:Array<JValue>);
	@:lead('{') @:trail('}') @:sep(',', tailRelax) JObject(entries:Array<JEntry>);
}

@:build(anyparse.macro.Build.buildParser(anyparse.grammar.json.JValue))
class JValueParser {}

@:build(anyparse.macro.Build.buildWriter(anyparse.grammar.json.JValue, anyparse.grammar.json.JValueWriteOptions))
class JValueWriter {}
```

`JValueParser.parse(text)` returns a `JValue`; `JValueWriter` prints one back through a
Wadler-style document IR. Each grammar can be built in two modes from one source: **Fast**
(plain types, throws on error) and **Tolerant** (spans, error collection, for tools).
Grammars shipped: Haxe (the one behind `apq`), JSON, S-expressions, Mermaid and the `ar`
binary archive. → [The grammar platform](https://github.com/AxGord/anyparse/blob/main/docs/guide/grammar.md) · [Architecture](https://github.com/AxGord/anyparse/blob/main/docs/architecture.md)

## Install

```sh
npm install -g anyparse-cli   # the prebuilt apq; needs only Node.js 18+, on macOS, Linux and Windows
```

Or through haxelib. It installs the same prebuilt package, and builds `apq` from the library's sources (that needs Haxe
4.3.4 or later) when npm cannot get it.

```sh
haxelib install anyparse
haxelib run anyparse install
```

Or build it from a checkout. That requires [Haxe](https://haxe.org) 4.3.4 or later, Node.js and the `hxnodejs` haxelib.

```sh
git clone https://github.com/AxGord/anyparse
cd anyparse
haxelib install hxnodejs
haxe bin/apq-js.hxml                  # builds bin/apq.js
ln -s "$PWD/bin/apq" ~/.local/bin/apq # put apq on PATH
```

A file argument's extension picks the grammar; inside this repository `apq` rebuilds the
engine when `src/` changes. → [Getting started](https://github.com/AxGord/anyparse/blob/main/docs/guide/getting-started.md)

## Quickstart

```sh
apq ast Sample.hx --select 'FnMember:area'   # look at the tree
apq search 'trace($x)' src/                  # find by shape
apq lint src/ --rule unused-import --fix     # fix one rule across a tree
apq --help                                   # every command
apq <command> --help                         # the flags of one
```

## Status

Phase 3 of the [roadmap](https://github.com/AxGord/anyparse/blob/main/docs/roadmap.md): the Haxe grammar, writer and tooling are in daily
use on this repository's own source. Query and refactoring commands work on Haxe (and the
edit ops on JSON); other languages arrive as grammar plugins. The Haxe writer is gated
against the haxe-formatter test corpus with a no-regression rule.

Not goals: an automatic cross-language translator, a native code backend, a
background-incremental parser. → [Design principles](https://github.com/AxGord/anyparse/blob/main/docs/design-principles.md)

## Contributing

Build and run the suite with `haxe test-js.hxml && node bin/test.js` (js/node is the only
runner); the test layers, gates and tooling are in [docs/testing.md](https://github.com/AxGord/anyparse/blob/main/docs/testing.md).
Where each document lives and what may go into it: [docs/README.md](https://github.com/AxGord/anyparse/blob/main/docs/README.md). A new
feature is documented in [docs/guide/](https://github.com/AxGord/anyparse/blob/main/docs/guide/README.md), never in this file.

## License

MIT. See [LICENSE](https://github.com/AxGord/anyparse/blob/main/LICENSE).
