# Changelog

What each release brings to a user of `apq` or of the library, newest first.

## 0.2.1 (2026-12-27)

Safer automatic fixes, files that keep their Windows line endings, and a Markdown grammar.

### Safer fixes

- In a project that publishes a library (a `haxelib.json` at its root), `apq lint --fix` no longer narrows public declarations on its own: it does not make a public field `final`, for example, because code outside the project may set it. The finding stays and says why it was not fixed. If nobody outside uses the library, set `closedWorld` to `true` for the rule.
- A fix that narrows a declaration is also held back when a project file outside the linted folders names it. The message names the file and the folder to add to `resolutionRoots`.
- `prefer-read-only-array` leaves `Array<T>` on a function that returns a fresh array, and puts it back where an earlier version had written `ReadOnlyArray<T>`.
- `apq set-doc` replaces only the doc comment right above the declaration. One that stands further up is kept and named in the answer; before, it was deleted silently.
- `apq replace-node` keeps the metadata or the modifiers of a declaration when the new source spells none of them, and its answer names what it kept and what it dropped. Before, they were lost silently. To take a modifier off, use `apq set-modifier`, or `apq patch` for `final`.

### Fixed

- `apq fmt` and the edit commands keep the line ending a file uses. Before, a checkout with CRLF was reported as unformatted, and writing it left mixed endings. `lineEnds.lineEndCharacter` in `hxformat.json` still decides when it names an ending.
- On Linux, a file saved just after a type check had started could be treated as unchanged.
- In a container that does not clean up ended processes, `apq` no longer waits for a lock whose holder has already ended.
- With `metadataRunMaxWeight` set, short metadata above a long one goes one per line.

### New

- `prefer-switch` also finds a run of early exits, `if (x == A) return …; if (x == B) return …;`, and turns it into one `switch`.
- `simplify-negated-compound` and `callback-out-param` recognise more code.
- The library has a Markdown grammar, `anyparse.grammar.markdown`: it reads a document as blocks (headings, code blocks, paragraphs) and writes it back byte for byte. It does not cover all of CommonMark.

[User guide](https://github.com/AxGord/anyparse/blob/v0.2.1/docs/guide/README.md) · [Lint rules](https://github.com/AxGord/anyparse/blob/v0.2.1/docs/lint-rules.md) · [npm](https://www.npmjs.com/package/anyparse-cli) · [haxelib](https://lib.haxe.org/p/anyparse/)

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
