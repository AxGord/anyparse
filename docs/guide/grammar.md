# The grammar platform

A `@:build` macro reads a grammar (Haxe types annotated with `@:lit`, `@:kw`,
`@:infix`, `@:prefix`, `@:postfix`, …) plus a `@:schema(Format)` and emits:

- **`buildParser`** — a specialized parser, in either **Fast** mode (bare types, throw
  on error, maximum throughput) or **Tolerant** mode (spans, error recovery, IDE-class
  use). Two parsers from one grammar, chosen at the call site. Its public `parse`/`parseWith`
  take the root; the build option `entries: [<type path>, …]` adds a `parse<Type>Node(text)` per
  listed grammar type, which reads a text as exactly one node of that type (whitespace only
  around it; a comment there is refused, the node having no slot to keep it) and throws
  `ParseError` on anything else, and `<type path>.<Ctor>` of a
  constructor holding a list between a lead and a trail literal adds `parse<Type><Ctor>Interior(text)`,
  which reads the list between them. The Haxe trivia parser lists the types a copied part fills
  (type, expression, function body, lambda parameter, import paths) and `HxStatement.BlockStmt`;
  `HaxeNodes` reads each part through them, with no Haxe text of its own around it.
- **`buildWriter`** — a writer/pretty-printer driving a Wadler-style Doc IR. **One AST,
  one writer** — no "emit text, then re-parse and reformat" two-pass pipeline. Its public
  `write`/`writeDoc` take the root; the build option `entries: [<type path>, …]` adds a
  `write<Type>Node(value, ?options): String` per listed grammar type, which writes one node of
  that type alone (no final newline) by the same rules that write it inside a file. The Haxe
  trivia writer lists its member, statement and expression types, and `HaxeConstructs` builds
  those constructs as typed nodes (`HaxeNodes`) and spells them through these entries.
- **`buildTransform`** — a deep, bottom-up whole-tree rewrite with per-node-type hooks
  (the multi-type generalization of `ExprTools.map`).

Parsing strategies are plugins (`Pratt`, `Kw`, `Lit`, `Prefix`/`Postfix`/`Ternary`,
`Re`, `Skip`, and `Bin` for binary formats). Grammars shipped today:

- **haxe** — the full language grammar (all five top-level decls, members, control flow,
  31 binary + prefix/postfix operators via Pratt, string interpolation, lambdas,
  literals) — parser + writer + the query plugin behind `apq`.
- **json** — a text format: parser + writer.
- **ar** — a binary archive (Unix `ar`): byte-perfect parser + writer through the same
  pipeline.
- **sexpr** — S-expression writer, used for the `ast` dump output.
- **markdown** — the blocks of a Markdown document (ATX headings, fenced code, thematic
  breaks, blank lines, and paragraphs that keep every other line as text): fast and span
  parsers + a byte-exact writer. It is a library package with no `--lang`; its limits are in
  [formats.md](../formats.md).

## Registering a grammar with the CLI

The CLI finds its grammars at compile time: every module on the build's classpath whose file
is named `<Name>QueryPlugin.hx` becomes a `--lang`. Its class implements `GrammarPlugin`, takes
no constructor argument and declares the statics `LANG` (the `--lang` name), `EXTENSIONS`
(lower case, with the dot), `MERGE` (`Declarations` for source, `Records` for data — how
`merge-file` takes a file apart) and, optionally, `recognises(text): Bool`, which lets stdin
with no `--lang` be told by its content. A new grammar package needs no CLI edit; a module that
carries the name and breaks this contract fails the build with a message naming it.

## Known limitations

- **Refactoring and typed analysis are Haxe-only.** The CLI parses every grammar that has a
  plugin (`--lang haxe | json | mermaid`), but the scope-correct refactorings, the type-aware
  lint rules and the binding-resolving queries are wired for the Haxe plugin alone. A JSON
  file gets the read commands and the element edit ops ([editing.md](editing.md)); no other
  grammar has a refactoring layer yet.
- **The Haxe grammar is broad, not exhaustive.** Some files of the haxe-formatter regression
  corpus still fail to parse; the current count is in the [roadmap](../roadmap.md).
- **`buildTransform` is not format-preserving.** It walks plain typed ASTs, so comments and
  spans do not survive a transform; a transform that carries them through is not built yet.
  Source rewriting today goes through the CLI ops, which splice spans and re-emit through the
  writer.

## Design goals

The project deliberately started from a universal-parser framing: be ready for the next
format or language rather than rewrite the same parser machinery each time. The points
below are the design direction — the [README](../../README.md) and the [roadmap](../roadmap.md) mark what is
delivered today.

- **Format-agnostic** — grammars for any format (JSON, XML, YAML, binary, custom)
  described declaratively as Haxe types with metadata. *Today: JSON, Haxe and the `ar`
  binary format.*
- **Language-agnostic** — programming languages handled by the same engine through
  Pratt, keyword/literal and (planned) indent-sensitive strategies.
- **Plugin architecture** — grammars and format descriptions live in their own packages;
  adding a language or format is a new package, not a core change.
- **Cross-family ready** — common AST types for language families (curly-brace, Lisp, ML)
  are themselves plugins, with a structural round-trip between families as an
  architectural contract. *Not yet implemented — see
  [`docs/cross-family-contract.md`](../cross-family-contract.md).*
- **Performance** — generated parsers and writers are specialized per type at compile
  time, targeting hand-written speed.

The **Fast/Tolerant** two-mode build and the **one-AST-one-writer** guarantee (described
at the top of this page) are part of this direction and already in place.

## Non-goals (by design)

- **Not an automatic cross-language translator.** Deep semantic translation between
  unlike languages (Python ↔ Rust) is out of scope; the platform provides infrastructure
  for *user-written* transforms, not magic.
- **Not a native code generator.** Integrate with LLVM/WASM if binary emission is needed.
- **Not a live-background incremental parser.** On-demand reparse with caching is in
  scope; continuous tree-sitter-style incrementality is not.
