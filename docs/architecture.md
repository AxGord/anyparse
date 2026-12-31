# Architecture

This document describes the full architectural model of anyparse. For the short strategic framing, see `../CLAUDE.md`. For non-negotiable rules, see `design-principles.md`.

## Two questions this architecture answers

Every decision in anyparse answers one or both of these questions:

1. **How do we describe an arbitrary format or language once, declaratively, so the macro can generate a fast specialized parser and writer for it?**
2. **How do we keep that description separate from the engine, so adding a new format is a plugin and not a core change?**

The entire architecture is a specific answer to these questions. When in doubt, check: does this decision serve declarative description, or plugin separation, or both?

## Core insight: grammar as data

A grammar in anyparse is **a Haxe type annotated with metadata**. The type's structure carries the tree shape; the metadata carries the literals, separators, operators, keywords, and policies.

```haxe
@:schema(JsonFormat)
enum JValue {
  @:lead("{") @:sep(",") @:trail("}")
  Object(entries:Array<JEntry>);

  @:lead("[") @:sep(",") @:trail("]")
  Array(items:Array<JValue>);

  Str(s:JString);
  Num(n:JNumber);

  @:lit("true")  True;
  @:lit("false") False;
  @:lit("null")  Null;
}
```

The macro reads this at compile time and generates specialized `parseJValue` and `writeJValue` functions. No runtime interpretation of grammar rules. No dynamic dispatch. No reflection. The generated code looks like hand-written recursive descent.

This matches the performance profile of serde in Rust, typia in TypeScript, kotlinx.serialization in Kotlin — all projects that use compile-time code generation from typed descriptions. The difference is that anyparse is **format-agnostic** (not tied to JSON like json2object or serde_json), **language-agnostic** (handles programming languages through Pratt and indent-aware strategies), and **cross-platform** (runs anywhere Haxe targets).

## Five-pass macro pipeline

```
User type annotated with metadata
         │
         ▼  ┌────────────────────────────────────┐
            │ 1. Shape analysis                  │
            │    Type → ShapeTree                │
            │    enum→Alt, class→Seq,            │
            │    Array<T>→Star, Null<T>→Opt      │
            └────────────────────────────────────┘
                          │
         ┌────────────────▼────────────────────┐
         │ 2. Strategy annotation (per-plugin) │
         │    Each strategy walks ShapeTree    │
         │    and writes to its own namespaced │
         │    annotation slots                 │
         └────────────────┬────────────────────┘
                          │
         ┌────────────────▼────────────────────┐
         │ 3. Lowering                         │
         │    ShapeTree → CoreIR               │
         │    Strategies with specialized      │
         │    lowering run here                │
         └────────────────┬────────────────────┘
                          │
         ┌────────────────▼────────────────────┐
         │ 4. Codegen                          │
         │    CoreIR → haxe.macro.Expr         │
         │    One mapper per CoreIR node       │
         │    Separate Fast/Tolerant variants  │
         └────────────────┬────────────────────┘
                          │
         ┌────────────────▼────────────────────┐
         │ 5. Runtime assembly                 │
         │    Parser class with contributed    │
         │    state fields and helper methods  │
         └─────────────────────────────────────┘
```

Passes 1, 3, 4, 5 are the common framework. Pass 2 is where all strategies live. Adding a new strategy = adding one file with an implementation of the `Strategy` interface. See `strategies.md` for the plugin contract.

**A `@:peg` typedef may take type parameters.** Shape analysis turns each applied instance (`HxConditionalCommaList<HxExpr>`) into a concrete typedef it defines once per compilation (`ShapeBuilder.concreteInstance`): the generic's fields with their metadata and positions, the arguments substituted, named `<Generic>_<Arg>…` (an argument outside the generic's package spells its whole path). Every later pass sees an ordinary typedef, so the rules generated for an instance are those of a hand-written copy under that name. The layout policy (`@:sep`, `@:fmt` flags) lives in the generic, so one generic serves exactly the hosts that share a policy; a name two different applications would share stops the build.

**As shipped, passes 3 and 4 are one pass.** `Lowering` and its `*Lowering` siblings emit `haxe.macro.Expr` for each rule directly, describing the rules in CoreIR's vocabulary conceptually; nothing outside `Strategy.lower`'s signature constructs or matches a `CoreIR` value (`Lowering`'s class doc records the reason — a `CoreIR → Expr` serializer would double the code with no observable benefit — and `docs/decisions.md` the line). CoreIR stays the design contract: the primitive set a strategy's `lower` may return and the family-neutral vocabulary `cross-family-contract.md` checks a proposal against.

`Lowering.generate` then rewrites the emitted rules in three fixed steps: span instrumentation (`SpanArgLowering`, span builds only), branch outlining (`BranchOutlining`: every enum-branch trial becomes a small static helper answering its value or `null`, so a failed late alternative is caught in a frame a few bytes long — V8 maps a baseline frame's PC to its bytecode offset by a linear scan, and a catch tens of KB into a choice rule cost ~100× a small frame's; `docs/decisions.md` N37), and the `@:memo` shells (`memoize`). The output of every step parses exactly what the input did; only the shape of the generated functions changes.

### Entry points — not every build runs all five

`Build` exposes one `@:build` entry per artefact, and each takes the passes it needs. `buildParser` runs all five. `buildWriter` runs 1, 2, 3, 4, 5 over the writer lowering (it registers the same strategies through `Build.registerStrategies`); `buildQueryWalker` runs 1, 3, 4, 5 over its own lowering with no strategy pass. `buildTransform`, `buildLexicalScan` and `buildExtentScan` need only the BASE shape, so the strategy-annotate, trivia and span passes are skipped.

`buildLexicalScan` is the smallest of them and the one worth knowing about, because it answers a question no parse can: **which bytes of a source are not code**, over raw and possibly unparseable text. It reads the grammar's `@:lexical` / `@:balanced` / `@:re` / `@:lead` / `@:trail` / `@:lit` plus the format's comment delimiters, lowers them to one region spec per non-code shape (`LexicalLowering`) and emits a specialised byte walk plus the two entries every consumer calls (`LexicalCodegen`), and a token reader over the same walks (`tokens`, behind `GrammarPlugin.tokenSpans`). `anyparse.grammar.haxe.query.HaxeLexicalRegions` is its production consumer, `unit.minilex.MiniLexScan` the second-grammar pin that proves nothing about Haxe survives inside the macro. See `strategies.md` § Lexical.

## CoreIR — the internal representation

CoreIR is a small enum of parser primitives that strategies lower into and codegen consumes. It is intentionally minimal. Any node that cannot be expressed in existing primitives is either wrapped in `Host` (an escape hatch) or is a signal that CoreIR needs to grow.

The enum itself, with each primitive's one-line contract, is `anyparse.core.CoreIR` (`src/anyparse/core/CoreIR.hx`, `#if macro`); `BinKind` beside it is the binary primitive vocabulary (declared for the `Bin` strategy; like every other slot, `bin.*` is emitted directly today). Read the primitives there in their groups — structural (`Empty`, `Seq`, `Alt`, `Star`, `Opt`, `Ref`), lexical (`Lit`, `Re`), lookahead (`And`, `Not`), capture and backreference (`Capture`, `Backref`), binding for context-dependent fields (`Bind`, `ExprRef`), construction (`Build`), binary (`Bin`, `Count`, `Switch`), transformation (`Decode`) and the `Host` escape hatch — and keep the list there, not here.

### Design principles for CoreIR

- **Family-agnostic primitives.** `Call(callee, args)` would be curly-specific. Instead, a "method call" is just `Seq([fieldAccess, Lit("("), args, Lit(")")])` — same shape as `(method obj a b)` in Lisp.
- **No statement/expression distinction.** Lisp has none. Curly languages introduce it in their family IR, not here.
- **Host as escape hatch only.** Strategies emit `Host` when a behavior genuinely cannot be expressed in other primitives (typically Pratt loops and indent push/pop). Overuse of `Host` is a code smell — it means a primitive is missing from CoreIR.
- **Every primitive must be reversible.** The writer walks CoreIR in reverse to emit output. If a node has no sensible "write" semantics, either the primitive is wrong or it needs an explicit write-side counterpart.

## Strategies as plugins

A strategy is a Haxe class implementing the `Strategy` interface. Each strategy owns a set of metadata tags, knows how to annotate ShapeTree nodes, and optionally lowers them into CoreIR. Strategies never emit Haxe code directly — they work through CoreIR.

The strategies `Build` registers (the list is `Build.registerStrategies`, called by `buildParser` and `buildWriter`; each class's `ownedMeta` is the authoritative tag list):

| Strategy | Owns meta | Purpose |
|---|---|---|
| `BaseShape` (a pass, not a plugin) | — | `enum→Alt`, `class→Seq`, `Array<T>→Star`, `Null<T>→Opt`, `abstract→Terminal`. |
| `Lit` | `@:lit`, `@:lead`, `@:trail`, `@:trailOpt`, `@:wrap`, `@:sep`, `@:sepAlt` | Literal text glue between fields. |
| `Re` | `@:re`, `@:scan`, `@:captureGroup` | Regex terminals for primitive-wrapping abstracts; `@:scan` names a runtime reader for a terminal no regex can bound. |
| `Kw` | `@:kw` | Keyword with word boundary. |
| `Skip` | `@:skip`, `@:ws` | Cross-cutting whitespace/comment consumption. |
| `Pratt` | `@:infix` | Operator-precedence climbing for binary infix operators. |
| `Prefix` | `@:prefix` | Unary prefix operators, bound tighter than any infix. |
| `Postfix` | `@:postfix` | Left-recursive postfix operators (field access, index, no-arg call). |
| `Ternary` | `@:ternary` | Mixfix `a ? b : c`, merged into the Pratt dispatch chain. |
| `Bin` | `@:bin`, `@:magic`, `@:align`, `@:length` | Binary format primitives. |

Planned, not shipped: `Capture` (`@:capture`, `@:match` — backreferences for XML-style tag matching), `Indent` (`@:indent(same/block/gt/suspend)`), `Recovery` (`@:commit`, `@:recover`, Tolerant mode only).

Every shipped strategy is annotate-only: `lower` returns `null`, and `Lowering` interprets the namespaced slots the strategy wrote (`lit.*`, `kw.*`, `pratt.*`, …). The `lower` hook is the plugin contract for a strategy that needs its own CoreIR shape; none does today.

Strategies compose through ordered annotation passes with declared dependencies (`runsAfter`, `runsBefore`). Conflicts on metadata ownership are caught at registration time.

See `strategies.md` for the full interface and per-strategy details.

## Formats as plugins

A format is a separate layer from a strategy. A **strategy** is a way of parsing (PEG descent, Pratt, indent-aware). A **format** is a description of a specific format's literal vocabulary and policies (JSON's `{`, `}`, `:`, `,`; its string escape rules; whether trailing commas are allowed; etc.).

The macro reads a format singleton's field initializers at compile time:

```haxe
final class JsonFormat implements TextFormat {
  public static final instance:JsonFormat = new JsonFormat();

  public var mappingOpen(default, null):String     = "{";
  public var mappingClose(default, null):String    = "}";
  public var sequenceOpen(default, null):Null<String>  = "[";
  public var sequenceClose(default, null):Null<String> = "]";
  public var keyValueSep(default, null):String     = ":";
  public var entrySep(default, null):String        = ",";
  public var whitespace(default, null):String      = " \t\n\r";
  public var lineComment(default, null):Null<String>     = null;
  public var blockComment(default, null):Null<BlockCommentDelims> = null;
  public var keySyntax(default, null):KeySyntax    = KeySyntax.Quoted;
  public var stringQuote(default, null):Array<String> = ['"'];
  public var fieldLookup(default, null):FieldLookup    = FieldLookup.ByName;
  public var trailingSep(default, null):TrailingSepPolicy = TrailingSepPolicy.Disallowed;
  public var onMissing(default, null):MissingPolicy    = MissingPolicy.Error;
  public var onUnknown(default, null):UnknownPolicy    = UnknownPolicy.Skip;
  // ... escape/unescape functions

  private function new() {}
}
```

Format classes expose a `public static final instance` singleton because their fields are pure configuration with no per-parse state. The writer and macro both read through the singleton; no allocation is needed per parse.

User schemas reference a format:

```haxe
@:peg @:schema(JsonFormat) @:ws
typedef User = {
  var id: Int;
  @:key('full-name') var name: String;
}
```

The macro:
1. Resolves `JsonFormat` type via `Context.getType`.
2. Reads its field initializers as compile-time constants.
3. Generates a parser specialized for `User` using JsonFormat's literals and policies.

**Critical property**: there is no built-in notion of "JSON". `JsonFormat` is an ordinary Haxe class in a library package. Users who need JSON5, HJSON, or their own format write their own format class — a clone of `JsonFormat` with the differing fields changed; the shipped formats are `final` and one class spells one format (`formats.md` § "Format composition — one class per format") — and apply it to their schemas. The library core knows nothing about specific formats.

Format families:

- `TextFormat` — structured text (JSON, YAML flow, TOML, INI). Mapping/sequence/scalar model.
- `BinaryFormat` — binary with tagged or length-prefixed layout. MessagePack, CBOR, protobuf.
- `TagTreeFormat` (future) — XML/HTML with elements + attributes + text content.
- `SectionedFormat` (future) — INI-like flat formats with section headers.
- `IndentedFormat` (future) — YAML block, Python subset.
- `TabularFormat` (future) — CSV, TSV, fixed-width.

Each family has its own interface with fields specific to that family's structural model. They all inherit from `Format` (which has only version, name, and encoding). Using one universal interface for all families was considered and rejected — it forces either tiny common denominator (useless) or giant union type (unmanageable).

See `formats.md` for interface details and how to write a format.

## Runtime

The runtime is what macro-generated parsers use at runtime. It is small and has zero knowledge of specific grammars.

```
anyparse.runtime/
├── Input.hx         — byte stream abstraction (StringInput.hx, BytesInput.hx)
├── Span.hx          — {from, to} with lazy line/col resolution
├── LineIndex.hx     — per-source line-start prefix index for repeated line/col lookups
├── ParseError.hx    — span + message + expected + severity (Severity.hx)
├── ParseResult.hx   — wrapper: { value, span, errors, complete }
├── Node.hx          — AST node metadata wrapper for Tolerant mode
├── Parser.hx        — context: input, pos, errors, cache, indentStack, captures, cancelled
├── ParseCache.hx    — interface; NoOpCache.hx is the default (a real cache is for incremental mode)
├── MemoEntry.hx     — one recorded run of a `@:memo` rule (value or error, end, trivia effect)
├── BodySkip.hx      — the declarations-only read: where a `@:skimmable` star field's run closes
├── PendingTrivia.hx — the trivia stash a Trivia-mode parser carries to the next `collectTrivia`
├── Trivial.hx       — the source-fidelity wrapper a `@:trivia` Star element parses into
├── UnknownField.hx  — an input key the schema has no field for, collected rather than dropped
└── EditDistance.hx  — the ceilinged Levenshtein every did-you-mean shares
```

Key design properties:

- **Thread-safe by construction.** No global mutable state. The entire runtime state lives in a `Parser` instance, passed as the first argument to every generated function.
- **Allocation minimized in Fast mode.** `ParseResult` and `Node` wrappers are only used in Tolerant mode. Fast mode returns bare AST values.
- **Cache opt-in.** By default, `Parser.cache` is `NoOpCache` — zero overhead. Real caching is plugged in only in incremental scenarios.
- **Packrat memo per rule, opt-in by grammar.** A grammar type marked `@:memo` records its operand unit's outcome (the atom wrapper of a Pratt enum, else the rule) per start position in the `Parser`, keyed also by the pending-trivia content, and replays it — `pos`, value or error, and the run's effect on the stash — instead of re-running. It exists for sibling alternatives that share a prefix and re-enter the same operand (`(e : T)` then `(e)`): unmemoized, a nest of them costs `2^depth`. `Parser.memoRuns` counts the runs that were not replays.
- **Declarations-only read, opt-in by grammar.** A delimited star field marked `@:skimmable` (Haxe: a function body's statements, `HxFnBlock.stmts`) is jumped from its single-character `@:lead` to the matching `@:trail` when the `Parser` carries a `BodySkip` — balanced over the grammar's own non-code regions and conditional-compilation directives, and read element by element wherever that balance is not proven. `ParsedRootProvider.parseDeclarationsRoot` is the entry, `IndexScope.declarationsOf` the one reader of a module outside the index built on it; a full parse sets no `BodySkip` and pays one null test per such field.
- **Cancellation optional.** `Parser.cancelled` is `() -> false` by default. Hot loops check it; if never true, cost is one inlined comparison.
- **Line/col lazy.** `Span` stores only byte offsets and resolves line/col by a linear walk per call. A caller resolving many offsets in the same text builds a `LineIndex` over it instead — a newline prefix index plus binary search, owned by the caller, not shared.

## Two compilation modes per grammar

Every `@:peg`-annotated type generates two parser artifacts:

### Fast

- Returns bare type `T`, not `ParseResult<Node<T>>`.
- Throws on first error — no collection, no recovery.
- Strict PEG — `@:commit`/`@:recover` metadata is ignored.
- No span tracking in AST nodes.
- No cache, cancellation, or token stream.
- Maximum throughput. Targets hand-written C speeds on hxcpp.

### Tolerant

- Returns `ParseResult<Node<T>>` with errors collected.
- Recovers from errors via `@:commit`/`@:recover` where declared.
- Every AST node wrapped in `Node<T>` with `span`, `errors`, `id`.
- Cache, cancellation, token stream — all configurable on the `Parser` context.
- Required for IDE, linters, refactor tools, anything showing user-facing error messages.

**Current implementation status: Fast-mode codegen.** The real pipeline is
`@:build`-driven (`Build.buildParser` on a marker class, e.g. `JValueFastParser`);
`buildParser`'s `spans` option sets `Mode.Tolerant` and synthesises the span-bearing
`*S` types, but error collection and `@:commit` / `@:recover` recovery are not
implemented (see roadmap Phase 2 non-deliverables). The mode-selection API below and
the "Tolerant by default" policy are the *planned* design, not current behavior:

```haxe
// PLANNED — not implemented yet
@:peg @:generate([Fast, Tolerant])
class JValue { ... }

// Use Fast for hot paths:
var v1 = JValueParser.parse(bytes);              // bare JValue

// Use Tolerant for diagnostics and IDE:
var v2 = JValueTolerantParser.parse(bytes, ctx);     // ParseResult<Node<JValue>>
```

**Planned default is Tolerant** (Fast opt-in per grammar when profiling justifies it).

## Writer and formatter

Writers are the inverse of parsers on the same CoreIR. The macro generates both from one grammar description. No separate formatter library, no two-pass `AST → text → re-parse → format` pipeline.

### Doc IR for text formats

Text writers build a `Doc` tree (Wadler-style pretty-printer IR) and hand it to `Renderer` which lays it out within a target line width. Binary writers emit bytes directly, skipping Doc entirely.

Doc primitives:

- `Empty`
- `Text(s)`
- `Line(flat)` — line break or its flat replacement
- `Nest(n, inner)` — indent
- `Group(inner)` — unit of flat-vs-broken decision
- `Concat(items)`

The renderer commits a group to flat mode if its flat content fits within the remaining width; otherwise it breaks and the inner line breaks become real newlines with current indent.

Every `Doc` ctor carries its own contract in `core/Doc.hx`. What follows is the part that belongs to the enum as a whole, and that a new ctor has to be read against.

### The Doc probe family

The probe family is the set of ctors whose width test reads the frame's INDENT rather than the live pen column, and so answers the same for every sibling rendered at that indent. The column-reading probes — `IfWidthExceeds`, `IfFirstLineExceeds`, `IfLineExceeds`, `IfResidualLineExceeds`, `IfFullLineExceeds`, `IfNaturalFirstLineFitsOpenDelim` — are a separate population and are not rows here. So is `IfTrailingCommentOverflows` (FU12): it renders its `code` child speculatively at the live pen (`Renderer.naturalSingleLineEnd`) and every static walker reads its FLAT side (the pre-knob emit); only the route walkers (`twoSides`, `unresolvedAlternative`) and `CollapsePass.children` see both branches.

They look interchangeable and are not. Each divergence below is justified only at its own call sites, and re-deriving one member's behaviour from another is how a wrong "every walker forwards to flatDoc" claim got written once already.

| ctor | probes | fits when | both-branch walkers descend |
|---|---|---|---|
| `IfArrowContinuationFits` | `indent + extraIndent + flatWidth` | `< n` (strict — calibrated to a continuation LINE, so the budget excludes the column `n` itself) | both branches (its two branches are genuinely different shapes: head glued vs paren opened) |
| `IfArrowContinuationFitsWithRest` | the row above PLUS `Renderer.flatTokenWidthOfRestStack` — what the pending work stack still emits on the SAME rendered line after this subtree | `< n`, same strict budget; its consumers pass `lineWidth + 1` because the tail is CHARGED rather than reserved | both branches |
| `IfIndentWidthExceeds` | `indent + flatWidth`; `anyparse.format.SiblingShare` is the only producer, and a width in its negative band is a slot `decide` has not resolved yet (`anyparse.macro.SiblingScope` refuses a grammar where one can reach the renderer); two more negative widths are `anyparse.core.LineSpan`, which asks the render loop whether a line break was written since a recorded point and measures no width | `<= n` (the `Group` family convention) | FLAT branch only (both branches wrap the same body — see its own doc) |
| `IfNaturalFirstLineExceeds` | measures `flatDoc`'s natural first line at render time | `< n` | both branches |
| `IfGluedFirstLineExceeds` | measures `flatDoc`'s natural first line at render time — same measurer as the row above, but called WITHOUT `resolveOpenDelim`, and followed by a second re-measure at the break indent (see its own doc: the width test alone is not the whole verdict) | `<= n` (the `Group` family convention), PLUS two break-side gates that can keep the flat branch even when `n` is exceeded | FLAT branch only (both branches wrap the same body — see its own doc) |

**Fits-strictness is a convention, not a typo.** The last two rows run the SAME measurer (`Renderer.naturalFirstLineWidth`) and disagree at the boundary by one column: `IfNaturalFirstLineExceeds` crosses on `>= n`, `IfGluedFirstLineExceeds` on `> n`. The first is calibrated to a continuation budget, the second to a whole rendered LINE against `maxLineLength`, where landing exactly on the limit fits. Unifying them MOVES the corpora, so the convention stands, and a new member picks its boundary from what it measures, never from the member it borrowed its measurer from.

The single-branch walkers (`DocMeasure`, `WrapList`, `D`, `BinaryChainEmit`, `MethodChainEmit`) are a separate axis again: each picks break-side or flat-side per its OWN contract, not per ctor. `DocMeasure.breakableHeadStep` takes the BREAK side for most of the family because it promises a LOWER bound on head width (a break branch leading with `Line` terminates the head at width 0), but the FLAT side for `IfArrowContinuationFits`, the one probe whose break branch is the WIDER shape. Its rest-aware sibling shares that arm for the family contract rather than for that reason: both of ITS layouts come from one `shape(…)` call with `cuddleLast` flipped, so neither side is wider.

### Layout measures

Two inputs decide one line or several. AST-shape classifiers answer what a node is. They are the layout weights the macro generates from the grammar's `@:weight` tags (`anyparse.macro.WeightLowering`: `exprLayoutWeight`, `metadataLayoutWeight`, …, on the scale glue `HxLayoutWeight` keeps), glue `HxComplexItems`, `HxTernaryBranchBlocks`, `HxCasePredLowering` and the macro-generated `metadataIsShort`. Rendered-width measures answer whether it fits: the WrapRules conditions, the `If*` probes, `ConstructFit`, `BodyFit` and `SiblingShare`. A layout weight serves only the first question. It is a cap beside width, never a replacement for it, and each decision's cap is its own option.

### The compile-time net, and its exact edge

The hand-written SPINE walkers carry an explicit arm per family member, and each one's OUTER switch is exhaustive — no `case _` — so a new ctor added to the enum fails to compile in every one of them instead of silently inheriting a default:

- `BinaryChainEmit.leadingOperandOpensDelim`;
- `MethodChainEmit.endsWithLineComment`;
- `WrapList`'s `lastVisibleText`, `firstVisibleText`, `firstVisibleTextIsFunctionKw`, `hasTopLevelElse`, `isMethodChainItem`, `isTopLevelChain`, `chainKeepFlatCandidate`, `bareArrowBodyBreaks`, `startsWithHardline`, `endsWithCloseDelim`, `endsWithCondEnd`.

Several of them also run a nested `case _` over a `Doc` INSIDE their leading/trailing `Concat` scan. Most forward to the recursive call, so the outer switch still catches the new ctor; **`isMethodChainItem`'s is an empty SKIP**, so after its outer compile error is fixed, a new ctor appearing as a `Concat` element there is still dropped. Fix that one by hand.

A FOURTH category is the one a census keeps missing: exhaustive `Doc -> Doc` REBUILDERS, which rebuild every ctor as itself while a caller transforms the children — `D.mapChildren` and `WrapList.groupifyInlineBodies`. Exhaustiveness catches a MISSING arm there and never a WRONG one, so a shared `case A(x), B(x):` arm silently rebuilds both as whichever ctor it names: that is how `groupifyInlineBodies` dropped the rest-awareness of `IfNaturalFirstLineExceedsWithRest`, and it moved no bytes, so no corpus could have found it (`WrapProbeRestAwarenessSliceTest` pins it at the `Doc` level instead). The rule for both: every arm rebuilds AS ITSELF, and a shared arm is only ever legal when it RETURNS rather than reconstructs.

Four more hand-written `Doc` switches keep `case _` DELIBERATELY and are outside the net. `MethodChainEmit.startsWithHardline`, `WrapList.isOPLShape` and `WrapList.isArrowBrkShape` match one exact structural signature each, so "anything else" is their answer, not a hole. `ElseIfCommentReflow.scan` is the fourth and inverts the reason: it ACCEPTS only the ctors it can prove belong to a construct's head line, so its `case _` is a refusal — a ctor added later fails closed there, the reflow declined and the source layout kept, instead of acquiring an anchor by default, which is the answer a new member wants.

Three of the spine walkers diverge from their own side for one family member, and each says why at the arm: `hasTopLevelElse` needs the `Nest`-carrying BREAK branch of the body-placement pair for its depth counter; `isMethodChainItem` reads that pair FLAT so a body separator is not mistaken for a dot-break; `startsWithHardline` reads `IfGluedFirstLineExceeds` FLAT because that probe's break branch opens with a hardline by construction, so a break-side read would answer "leads with a newline" for every glued body in the tree.

`DocProbeFamilyWalkerTest` pins every side of the walkers the family sweep touched; the rest are pinned only by the corpora. `IfArrowContinuationFitsWithRest` needs no rows of its own there: every spine walker reaches it through the SAME alternative list as its plain sibling, so the two cannot answer differently and a regression in either arm is a regression in both.

**Before adding a member**, fill in its probe-family row, and check every walker rather than copying a neighbour's alternative list. If the new member merges into an existing arm, say so here instead of duplicating the sweep.

### FormatOptions

Writers take a runtime `FormatOptions` parameter controlling indent, line width, comma placement, quote style, and other stylistic choices. The macro generates code that consults these options at each decision point. One writer, multiple outputs — pretty, compact, canonical — without code duplication.

Writer philosophy (load-bearing decision): **writing is `format(ast, options)`** — the writer regenerates output from the AST and the options, never by patching the source text. What the AST carries decides what survives: the plain parser drops whitespace, comments and layout choices, so its writer produces the canonical output for the chosen options; the trivia-mode parser (`@:trivia` Stars parse into `anyparse.runtime.Trivial<T>`) records comments and the blank-line / newline shape as data on the AST, and the `keep` policies read that data — still one pass through the same writer, not a source-preserving second one. `design-principles.md` § 6 states the rule and what it does and does not promise.

### A `#if` region the parser captured raw

One AST, one writer has exactly one boundary, and it is conditional compilation. A `#if ... #end` region whose bytes are not a balanced subtree IN THEIR GRAMMATICAL POSITION — a `try {` whose `catch` closes in another region, an `else` whose `if` is outside it, a dangling operator, a bare `case` label — cannot be a node, so the grammar falls back to a raw byte capture (Haxe: `CondSpliceStmt` / `CondSpliceTail` / `CondSharedBodyDecl` / `MetaCondStmt` / …, listed in `RefShape.opaqueCondRegionKinds` — a list no grammar writes: a region can only be captured raw through a TERMINAL, so the grammar marks its raw-capture terminals `@:condRegionRaw` and the query-walker macro walks each ctor's own production to the terminals it reaches). The bytes the fallback ctor leaves unmodelled project no nodes, so the writer re-emits exactly those verbatim while reformatting everything around them — several of the ctors do keep children INSIDE the region, and those are formatted like any other subtree (`OpaqueCondRegion.formatted`) — and the name-driven mutating ops refuse over such a region rather than part-applying. One collector answers both consumers: `anyparse.query.CondRegionScan.opaqueCondRegions`. The nearest thing to a bracket test anywhere on the capture path is `HxCondBlockOpenRaw`'s `\{\s*#end` — a token-SHAPE constraint picking WHICH raw ctor a region takes, never whether it is raw at all.

**A raw capture is only as wide as the position that has a fallback.** A statement-level `#if` region with a branch that does not parse is kept raw and the file still parses; a `#if` that splits a field or function NAME, a TYPE, or the class header has no such fallback, so a branch of it that does not parse fails the whole file (a split in the MODIFIERS is still kept raw). One construct the grammar does not parse today is `var final : Bool;` (an open defect, tracked in `.claude/batch/hxq-bugs.md`).

**The predicate is the grammar's fallback ctor, never a bracket count** — worth stating outright, because the bracket reading is the one the shape invites and it has been proposed and refuted twice (the census over three trees that decided it is in `docs/journal/architecture-log.md`). Most raw regions balance their braces and a brace rule would miss every one of them, while the one region it does flag formats fine — and that false positive is a defect of the metric rather than a near miss: a brace count over the region's code bytes adds up BOTH mutually exclusive arms of `#if a … { #else … { #end … }`, and no configuration of the file ever holds both — so "how the brackets balance" is not even well defined over a region with an `#else`. `unit.query.OpaqueCondRegionScanTest` pins one fixture per class (construct-cutting with balanced braces, construct-cutting with unbalanced braces, unbalanced-yet-formatted), and the mutation arm `M-OPAQUE-REGION-BRACE-DELTA` is the refuted rule itself.

**What the refusal does NOT read is the region's own DIRECTIVES.** They lie in the unmodelled byte runs like everything else the model dropped, and they carry identifier-shaped tokens that name no binding: a `#if` condition names build flags, `#end` and `#else` name nothing. Read as ordinary bytes they refused correct work — a rename of a local `debug` standing beside `#if debug` was declined by the directive that guards it, fail-CLOSED and therefore invisible. `CondDirectives.scan` delimits the directive runs (keyword plus condition) and `CondRegionScan.opaqueCondRegionMentioning` scans only what is left; the branch bodies between them are untouched, so a reference written inside the region still refuses. The directive KEYWORDS were already exempt through `SourceText.mentionsIdent`, which skips an identifier directly preceded by `#`, which is why the CONDITION was the surviving half of the same mistake. Every name the change freed on a real tree was a compile-time define and none was a name the file's own tree carried (the Pony reading is in the journal).

The directive reader is given NO lexical mask here, and that is the more precise read rather than a shortcut. Every other consumer of `CondDirectives.scan` asks the lexer which `#if` is real, because it is scanning ordinary source where one may sit in a comment or a string. Inside a region the parser captured raw the two directions are not symmetric: masking a directive-shaped token that turns out to live in a comment or a string can only drop a mention living in that same comment or string — a refusal the scan already calls one it would rather not make — while failing to mask a real directive keeps a refusal that is simply wrong, and the reader does lose directives after an unterminated literal. So no lexical answer can make the gate fail OPEN, and consulting one can make it refuse where it should not.

## The CLI layer

`apq` is the platform's own first consumer: a query, refactor and lint CLI written entirely against the public parser, writer and check layers. It is where the architecture is dogfooded, so its own shape is part of the architecture rather than an accident of one binary.

```
anyparse.query/
├── Cli.hx                  — the process entry point: argv -> exit status
└── cli/
    ├── CliIo.hx            — process IO: the two streams, file reads, the staged
    │                         (crash-safe) file write, stdin, the progress line
    ├── CliArgs.hx          — argv -> values: one flag's value, --limit, <line>:<col>,
    │                         the plugin --lang names, the hxformat.json a file is
    │                         governed by, a glob or directory -> the file list
    ├── CliWalk.hx          — the shared multi-file walk: parse-or-record-a-skip,
    │                         hit capping, the nudge a 0-hit walk prints
    ├── CliEdit.hx          — the edit pipeline: resolve an address, then turn an
    │                         EditResult into a written file, a stdout preview or a
    │                         diagnostic — so --write means one thing everywhere
    ├── WriteFailure.hx     — a write that did not happen, carrying its file
    ├── CliCommand.hx       — one subcommand: name, summary, usage, run
    ├── CliContext.hx       — what ONE invocation knows about itself
    ├── CliRegistry.hx      — the inventory the dispatcher and --help both read
    └── command/            — one module per migrated command
```

### A command is a thing, not a `case` arm

Every CLI command is the same four parts — a name, the line it contributes to `apq --help`, its own `--help` page, and the run. Written as a `case` arm plus a `printXUsage` plus a `runX` plus a literal in the top-level usage text, nothing holds the four together: a command can be dispatched and never listed, or listed and never dispatched, and only a reader notices.

`CliCommand` makes the four parts one type and `CliRegistry` makes the inventory explicit — the same answer the test suite got when its hand-written runner became a generated registry. A command that is not in the registry does not exist; one that is gets its `--help` line from its own `summary()`.

`Cli` is four members — `main`, `run`, `dispatch`, `printUsage` — where `dispatch` is a registry lookup plus the unknown-subcommand path and `printUsage` a loop over `CliRegistry.commands()`. Every command lives under `src/anyparse/query/cli/command/`, one module per command, except the two whose exclusive members did not fit one type under the member / line caps and are split by concern (`LintCommand` + `LintFixDriver` + `LintFixVerify` + `LintFixLedger`; `ReconCommand` + `ReconPredict`). `apq --help` kept the page the hand-written dispatcher printed: the over-long names were hand-aligned to no rule, and `CliRegistry` carries that as data (`helpGap`) rather than normalising a user-visible column. Eight module-level types (`TestSummary*`, `ReconCluster`, `RuleEdits`, `FmtRunResult`, `RuleFixOutcome`) still sit in `Cli.hx` because tests in three packages resolve them through `import anyparse.query.Cli`.

### Invariant 1 at this layer

The support modules hold no state — every member is a pure function of its arguments plus the process — and `CliRegistry.commands()` allocates a fresh command per call rather than memoising a shared array, because a shared registry is the process-scoped shape invariant 1 exists to keep out, however stateless today's implementations happen to be.

What a run legitimately needs to remember goes on `CliContext`, an instance created per invocation and handed to the command. `--exit-on-empty` is the live example: parsed once by the dispatcher, consumed much later by whichever find-walker the run ended in. `Cli` carried it across that gap in a `private static var` — the one piece of process-scoped mutable state in the CLI, and the shape a second run in the same process can observe. A field on a per-run instance is the same value with none of that; that static went with the last `case` arm; nothing in the CLI layer is process-scoped now, and nothing mechanical pins that a command stays stateless (a `static var` on a `CliCommand` is caught by no lint rule and no test — an open item).

### One question, one owner — found by the question

A component that answers a question states it in its doc comment's first sentence, and the one owner of a question says so as `the one answer to "<question>"`. `apq owner "<question words>" <scope>` (`OwnerIndex`, over the scope's `SymbolIndex` and the doc each declaration owns, `SourceSlice.leadingDocBlock`) ranks the types and members whose names and docs carry the question's terms; `--list` prints the stated questions with their owners. It exists because `refs` / `callers` find a component by NAME, and the copy a review most often finds is logic written beside an owner its author could not name. An owner found is called or extended in place.

## The Haxe grammar package cut

`anyparse.grammar.haxe` is one flat package today beside the `format` and `checkstyle` subpackages. This section is the target layout, cut by what each type refers to and is referred to by (`apq mentions` over type positions, value bindings and leaves, plus `apq graph` imports), not by name prefix. It is a plan: a type changes package only when its migration slice lands, and a status line per package is added then.

**The grammar is one strongly connected component.** `HxExpr`, `HxStatement`, `HxFnBody`, the declarations and the `#if` wrappers refer to one another, so no cut makes the packages a DAG and none tries to. A package is a unit of reading and ownership; Haxe allows package cycles, so cross-package references cost an `import`, nothing else. The edges that cross packages most are `decl` ↔ `cond`, `cond` ↔ `expr`, `cond` ↔ `stmt` (the wrappers exist for every family), `decl` → `types` and `expr` / `decl` → `lit`.

| Package | Role and members |
|---|---|
| `…haxe.cond` | `#if` / `#elseif` regions: every conditional wrapper, its splice and raw shapes, the `#if` condition grammar. Status: moved. One package by feature: its types serve every other family, so most of its cross-package edges are inherent. Members: `HxCondAltRaw`, `HxCondBlockCloseRaw`, `HxCondBlockOpenRaw`, `HxCondBlockTailRaw`, `HxCondClosedMemberRaw`, `HxCondDeclPrefix`, `HxCondElseLit`, `HxCondEndLit`, `HxCondExprReader`, `HxCondFlagPairs`, `HxCondModPrefix`, `HxCondNameFnDecl`, `HxCondSemiAssign`, `HxCondSemiElseif`, `HxCondSemiRegion`, `HxCondSemiValue`, `HxCondSharedBodyDecl`, `HxCondSharedBodyMember`, `HxCondSigFnDecl`, `HxCondSigRaw`, `HxCondSpliceBlockOpen`, `HxCondSpliceBlockTail`, `HxCondSpliceCallOpen`, `HxCondSpliceCallOpenRaw`, `HxCondSpliceCase`, `HxCondSpliceClosedRaw`, `HxCondSpliceClosedRegion`, `HxCondSpliceExpr`, `HxCondSpliceListTail`, `HxCondSpliceOpExpr`, `HxCondSpliceOpLit`, `HxCondSpliceOpTail`, `HxCondSpliceOpTerm`, `HxCondSpliceRaw`, `HxCondSpliceStmt`, `HxCondSpliceSwitchOpen`, `HxCondSpliceTailBody`, `HxCondSwitchOpenRaw`, `HxCondTypeParamMore`, `HxCondValue`, `HxCondValueParser`, `HxCondValueSpanParser`, `HxCondValueWalker`, `HxConditionalBlock`, `HxConditionalCommaList`, `HxConditionalDecl`, `HxConditionalExpr`, `HxConditionalFnBody`, `HxConditionalFnName`, `HxConditionalInline`, `HxConditionalParam`, `HxConditionalSemiExpr`, `HxConditionalSemiExprElse`, `HxConditionalStmt`, `HxConditionalType`, `HxConditionalTypeElse`, `HxConditionalVarInit`, `HxElseifBlock`, `HxElseifCommaList`, `HxElseifDecl`, `HxElseifExpr`, `HxElseifFnBody`, `HxElseifFnName`, `HxElseifInline`, `HxElseifParam`, `HxElseifSemiExpr`, `HxElseifStmt`, `HxElseifType`, `HxFnNameRegion`, `HxNoSemiAhead`, `HxPpCond`, `HxPpCondBlank`, `HxPpCondBlankScan`, `HxPpCondComment`, `HxPpCondFlag`, `HxPpCondFormat`, `HxPpCondGroup`, `HxPpCondGroupItem`, `HxPpCondLit`, `HxPpCondNumber`, `HxPpCondQuoted`, `HxPpCondScan`, `HxPpCondText`, `HxVarInitRegion`, `HxVarSemiCondInitDecl`, `HxVarSemiInitRegion` |
| `…haxe.decl` | Declarations: module-level decls, class/abstract/enum/interface/typedef/fn/var heads and bodies, members, parameters, anonymous-structure fields. Status: moved. Members: `HxAbstractClause`, `HxAbstractDecl`, `HxAbstractDeclHead`, `HxAccessClause`, `HxAnonField`, `HxAnonFieldBody`, `HxAnonMember`, `HxAnonVarBody`, `HxClassDecl`, `HxClassDeclHead`, `HxClassMember`, `HxDecl`, `HxDeclHead`, `HxEnumCtor`, `HxEnumCtorDecl`, `HxEnumDecl`, `HxEnumMember`, `HxEnumSimpleCtorDecl`, `HxErrorMsg`, `HxFinalDecl`, `HxFinalModifierMember`, `HxFnBlock`, `HxFnBody`, `HxFnDecl`, `HxHeritageClause`, `HxImportAlias`, `HxImportAliasIn`, `HxInterfaceDecl`, `HxMacroClass`, `HxMacroClassHead`, `HxMacroClassName`, `HxMemberDecl`, `HxParam`, `HxParamBody`, `HxTopLevelDecl`, `HxTypedefDecl`, `HxUntypedFnBody`, `HxVarDecl`, `HxVarMore`, `HxWildPath` |
| `…haxe.expr` | Expressions: `HxExpr` and everything only an expression reaches (lambdas, object literals, `new`, comprehensions, typed casts). Status: moved. Members: `HxArrowParam`, `HxArrowParamBody`, `HxArrowParamProjection`, `HxCatchClauseExpr`, `HxComprehension`, `HxDollarReif`, `HxECheckType`, `HxExpr`, `HxFnExpr`, `HxFnExprBody`, `HxForExpr`, `HxForReif`, `HxIfExpr`, `HxKeyValueBinder`, `HxLambdaParam`, `HxLambdaParamBody`, `HxNamedFnExpr`, `HxNewExpr`, `HxObjectField`, `HxObjectFieldBody`, `HxObjectLit`, `HxParenLambda`, `HxThinParenLambda`, `HxTryCatchExpr`, `HxTypedCast`, `HxWhileExpr` |
| `…haxe.stmt` | Statements: `HxStatement` and the control-flow shapes (if/for/while/do/switch/try, case and catch clauses). Status: moved. Members: `HxCaseBranch`, `HxCasePattern`, `HxCasePatternBody`, `HxCatchClause`, `HxCatchClauseStmtBare`, `HxCatchParam`, `HxDefaultBranch`, `HxDoWhileBody`, `HxDoWhileStmt`, `HxForStmt`, `HxIfStmt`, `HxStatement`, `HxSwitchCase`, `HxSwitchStmt`, `HxSwitchStmtBare`, `HxTryCatchStmt`, `HxTryCatchStmtBare`, `HxWhileStmt` |
| `…haxe.types` | Type syntax: type references, arguments and parameter declarations, intersection and arrow function types. Status: moved. Members: `HxArrowFnType`, `HxNewTypeName`, `HxType`, `HxTypeArg`, `HxTypeName`, `HxTypeParamDecl`, `HxTypeRef` |
| `…haxe.lit` | Leaf terminals (literals, identifier-like leaves) and the string-interpolation shapes (escapes, segments, `HxInterpString`). Status: moved. Members: `HxDecodedChar`, `HxDoubleStringLit`, `HxExprIdentLit`, `HxFieldNameLit`, `HxFloatLit`, `HxFnNameLit`, `HxHexLit`, `HxIdentLit`, `HxIntLit`, `HxInterpProjection`, `HxInterpString`, `HxObjectKeyLit`, `HxRegexLit`, `HxStringEscape`, `HxStringLitSegment`, `HxStringSegment`, `HxVarNameLit`, `HxWordLit` |
| `…haxe.meta` | Annotations and modifiers. Status: moved. Members: `HxMemberModifier`, `HxMetaCallArgs`, `HxMetaCondStmt`, `HxMetaExpr`, `HxMetaName`, `HxMetaNameTight`, `HxMetaRaw`, `HxMetaStmt`, `HxMetadata`, `HxMetadataUtil`, `HxModifier` |
| `…haxe.query` | The `apq` plugin and its support: `HaxeQueryPlugin`, the walker, ref shape and the `Haxe*Support` helpers. Status: moved. Members: `HaxeAmbientImports`, `HaxeBooleanLogicSupport`, `HaxeCallbackMods`, `HaxeConstructs`, `HaxeControlFlowSupport`, `HaxeIdentifierCase`, `HaxeLexicalRegions`, `HaxeNamingSupport`, `HaxePatternFragment`, `HaxePropertyStorage`, `HaxeQueryPlugin`, `HaxeQueryWalker`, `HaxeRefShape`, `HaxeStringFoldSupport`, `HaxeTypeRewrites` |
| `…haxe.glue` | Macro-side lowering helpers the grammar owns (`HxAstPredLowering`, `HxPredBuild`, ...). Status: moved. Members: `HxAstPredLowering`, `HxCasePredLowering`, `HxComplexItems`, `HxPredBuild`, `HxTernaryBranchBlocks` |
| `…haxe.format` | Joins the existing `format` package: `hxformat.json` reading and write-option rewrites. Status: moved. Members: `HaxeFormatConfigDiagnostics`, `HaxeFormatConfigIssues`, `HaxeFormatConfigLoader`, `HaxeFormatValues`, `HxListsKeepSource`, `HxTypedOptionsRewrite` |
| `…haxe.checkstyle` | Joins the existing `checkstyle` package. Status: moved. Members: `CheckstyleConfigFinder`, `CheckstyleConfigLoader` |
| `anyparse.grammar.haxe` | Stays: the three entry points (`HxModule`, `HaxeParser`, `HaxeModuleParser`), the other generated-parser/writer markers and their public surface (`HaxeModuleSpanParser`, `HaxeModuleTriviaParser`, `HaxeModuleTriviaWriter`, `HxModuleWriter`, `HxModuleAst`, `HxModuleWriteOptions`, `HaxeFormat`), the `AstPreds*` marker classes, and the two readers of the synthesised `Pairs` modules (`HaxeMemberGap`, `HxTypeSyntax`). Members: `AstPreds`, `AstPredsS`, `AstPredsT`, `HaxeFormat`, `HaxeMemberGap`, `HaxeModuleParser`, `HaxeModuleSpanParser`, `HaxeModuleTriviaParser`, `HaxeModuleTriviaWriter`, `HaxeParser`, `HxModule`, `HxModuleAst`, `HxModuleWriteOptions`, `HxModuleWriter`, `HxTypeSyntax` |

Cohesion calls that override the name prefix: `HxCondNameFnDecl`, `HxCondSigFnDecl`, `HxCondSplice*` read closer to `decl`, `expr` and `stmt` than to the other `cond` types, but stay in `cond` so one feature is one package; `HxFnBody` and `HxTopLevelDecl` stay in `decl` although the `#if` wrappers are their loudest neighbours; `HxTypeParamDecl` and `HxTypeName` stay in `types` although `decl` refers to them most; `HxModifier` / `HxMemberModifier` stay in `meta`. `cond` moved as one package: a `cond.splice` split would separate the splice shapes from the wrappers they serve and is not taken.

### Moving types — what the tool does and refuses

The migration tool is the module form of `apq move`: `apq move <file>... --to <dir> [<file>... --to <dir>]... --write`. It relocates whole modules, rewrites every spelling of the old module path (imports, `using`, `@:allow` / `@:access` arguments, qualified code, string literals such as the pred-lowering type names, comments), carries the module's `<Name>Test` mirror, follows the per-package arm documents and the declared registries, and puts the write back when a configured compiler-oracle build breaks. The per-type form (`apq move <file> --select … <dest-file>`, `--scope` taking ONE directory) is not the tool for this: it leaves the emptied source file behind, does not follow arms addressed by constructor, and refuses a type whose generated marker class names it by a fully-qualified `@:build` argument.

Two things stand between the grammar and this tool:

- **The generated `Pairs` modules assume one package.** The span and trivia synthesis defines `<root package>.spans.Pairs` / `.trivia.Pairs`, but the consumers (`Lowering`, `WriterLowering`, `TriviaTailRehome`, `AstPredLowering`) derive the same path from each RULE's package. A rule moved out of the root package therefore resolves a module that does not exist. Terminal types (the abstract leaves of `lit`) are not paired and move freely; every other rule, `lit`'s `HxInterpString` and `HxStringSegment` among them, needs the consumers to ask the root's package, which is a macro change, not a move.
- **A prefix literal of the old package refuses the move — a defect of the op.** `LexicalRegionsSeamTest` spells `'anyparse.grammar.haxe.'` as a `startsWith` prefix. The package survives every planned move (the root keeps `HxModule` and the parsers, every subpackage still starts with the prefix), so the literal stays correct and the op's composed-path refusal is a false positive for a prefix whose package still exists. The op is to be taught that case; respelling the literal would only hide it from the guard.

`HaxeMemberGap`, which imports the generated `Pairs` modules, failed to typecheck when moved to another package on its own; `HxTypeSyntax` imports `spans.Pairs` the same way and stays with it at the root, untested. The same error also appears after any paired non-terminal moves, so the symptom is not proof of a separate cause.

## Cross-family IR

Not in scope for initial implementation. When it appears:

- `CurlyBraceFamilyAst` — common IR for C-family OO languages.
- `LispFamilyAst` — common IR for Lisp family.
- `MLFamilyAst` — functional ML family.

Each grammar projects onto the relevant family IR through a standard transformation. A bridge between two family IRs is a separate package (`anyparse-bridge-curly-lisp`, `anyparse-bridge-curly-ml`). Bridges are optional and ship only for pairs that matter.

The round-trip invariant for CoreIR is that curly ↔ Lisp structural conversion must work at layer 1 (structural transfer). See `cross-family-contract.md`.

## What is missing and why

Honest list of things that are *not* in the architecture and *why*:

- **Continuous incremental parsing.** Requires background threads, rope buffers, edit streaming. Tree-sitter territory. We do on-demand reparse with caching, which covers most non-live use cases.
- **Deep semantic translation.** Translating Python to Rust requires type inference, library mapping, ownership analysis. We provide AST transformation framework; semantic translation is user code built on top.
- **Native code backends.** LLVM IR writer is feasible as "just another format writer". A full native backend is not. Integrate, don't compete.
- **Full error recovery at tree-sitter quality.** Our Tolerant mode handles `@:commit`/`@:recover` at rule boundaries, which is enough for CLI tools and batch linters. True IDE-grade partial parsing of intentionally broken code is a research-level problem beyond our scope.

These gaps are deliberate. Attempting them would bloat the core beyond what one or two developers can maintain, and would not meaningfully serve the use cases this platform actually targets.

## Further reading

- `design-principles.md` — why each invariant exists, which pain point motivated it.
- `roadmap.md` — the phased plan from walking skeleton to AS3 replacement and beyond.
- `strategies.md` — writing a plugin strategy.
- `formats.md` — writing a format.
- `testing.md` — test layers and when to use each.
- `cross-family-contract.md` — round-trip invariant specifics.
