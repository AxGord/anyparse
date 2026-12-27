# Changelog

What each release brings to a user of `apq` or of the library, newest first.

## 0.2.0 (2026-12-25)

The first public release: `apq`, a command-line tool that finds, edits, formats and lints Haxe code by its structure, and the parser platform it is built on.

### Install

```sh
npm install -g anyparse-cli
```

or through haxelib:

```sh
haxelib install anyparse
haxelib run anyparse install
```

The library needs Haxe 4.3.4 or later.

### What is in it

- **Query**: search by code shape (`apq search '$a * $b'`), scope-resolved references, type uses, change impact, callers and callees.
- **Refactor**: rename, inline, extract, move, change a signature, in one file or across a project. A rewrite that does not parse again is refused, not written.
- **Edit**: insert, replace and remove members, statements, imports, metadata and doc comments at an address in the tree. The same operations edit JSON files and keep their layout.
- **Format**: reads the project's `hxformat.json`.
- **Lint**: close to two hundred rules, many with an automatic fix, configured per directory with `apq.json`. The Haxe compiler can check risky fixes before they are kept.
- **Grammar platform**: describe a format or a language as Haxe types with metadata, and a macro generates its parser and writer.

### Good to know

- On Windows both packages install, and `apq` lints and formats a file there. The full test suite runs on Linux only so far.
- Before 1.0, commands and options may still change between versions.

[User guide](https://github.com/AxGord/anyparse/blob/v0.2.0/docs/guide/README.md) · [Lint rules](https://github.com/AxGord/anyparse/blob/v0.2.0/docs/lint-rules.md) · [npm](https://www.npmjs.com/package/anyparse-cli) · [haxelib](https://lib.haxe.org/p/anyparse/)
