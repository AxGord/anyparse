# Changelog

What each release brings to a user of `apq` or of the library, newest first.

## 0.2.2 (2026-12-29)

Linting one file now gives the same findings as linting the whole project for many more rules, and several automatic fixes no longer produce code that fails to compile or behaves differently.

### Linting a part of a project

- Rules that need to see other files, such as `unused-import`, `prefer-inline`, `prefer-final-field` and `prefer-read-only-array`, now read them from the folders in `resolutionRoots` and report only on the files you asked about. A lint of one file may therefore show findings it missed before, or drop ones that were wrong. `--fix` judges by the same files, and a finding whose fix would have to write a file outside the run is reported with the reason and not fixed.
- `member-order` in a run narrowed to some lines, with `--changed-since` for example, reports each misplaced member inside them. Before, it reported only the first one of the type, so a new member in the wrong place could go unnoticed.

### Safer fixes

- `prefer-switch` and `prefer-switch-expression` report an `if` / `else if` chain but do not rewrite it when the code relies on its null check and would not compile as a `switch` under null safety.
- `prefer-if-expression-return` no longer joins two guards with `||` when the second one relies on the null check of the first.
- `prefer-case-capture-pattern` moves an enum constructor into the pattern only where the value may safely be null. Before, the rewritten `switch` could fail with a null access.
- A variable passed to target code (`untyped __cpp__`, `untyped __js__`, `js.Syntax.code`) or to `cpp.Pointer.addressOf` counts as possibly written there. `prefer-final`, `prefer-inline` and other rules no longer treat it as never reassigned, and `apq refs --writes` lists such places.
- `unused-case-binder` no longer replaces a constant declared in another file with `_` when only one file is linted.
- `apq set-doc` leaves a plain `/* … */` comment above a declaration, such as a licence header, where it is. Before, it was replaced by the new doc comment.

### Fixed

- `apq lint` with a `compilerOracle` could wait forever for a Haxe compiler server that did not answer, on Linux above all. Its type checks now have a time limit: the server is ended and the build is compiled without it.
- When the compiler rejects the `prefer-final-typedef-fields` fix of one short typedef, the other typedefs of the file normally still get theirs. The rule also finds short typedefs it used to skip, such as ones with a field of type `Int -> (Void)`.

### Faster

- With a `compilerOracle`, a second checkout of the same content, such as a git worktree, reuses the compiler's answers instead of compiling again. Editing a file the build does not use, such as a document, costs no compile either.
- `unused-type` and `prefer-private-secondary-type` read the project once per run, not once per type they consider.

[User guide](https://github.com/AxGord/anyparse/blob/v0.2.2/docs/guide/README.md) · [Lint rules](https://github.com/AxGord/anyparse/blob/v0.2.2/docs/lint-rules.md) · [npm](https://www.npmjs.com/package/anyparse-cli) · [haxelib](https://lib.haxe.org/p/anyparse/)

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
