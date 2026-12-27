# docs/ — what each file is for

Every file under `docs/` has ONE of six roles, and the role decides what may be written into it:

| role | what it holds | who reads it | numbers? |
|---|---|---|---|
| **guide** | how to use the tools: what a command or a lint rule does for its user, its flags, its configuration — current tense | users, and agents driving the tools | never |
| **reference** | a contract: what a component, gate or command proves, its rules, how to run it — current tense, short | agents, every session | never — a reading belongs in the commit message and the journal |
| **journal** | readings of one tree at one moment, slice narratives, campaign tables — moved verbatim out of a reference, under the heading they were written for | nobody by default; `git log -S` and the ledger's citations | yes, stamped with the tree they measured |
| **ledger** | one line per refuted hypothesis: what → why not → the slice with the detail | anyone about to have the same idea | the slice id only |
| **roadmap** | phases, deliverables, exit conditions | the session boundary | counts go stale within a slice — the authoritative counts are the gates' own output |
| **archive** | closed slice histories, kept whole | nobody by default | yes, cold |

A contract lives in ONE place. When a class doc owns it (a registry's record shape, a check's refusals, a command's flags), the reference names the class and says what the reader gets there; it does not retell it. Sizes below are `wc -c` readings of the tree this table was written on.

## The map

| file | role | size | overlaps with code | purpose |
|---|---|---:|---|---|
| [`guide/README.md`](guide/README.md) | guide | 1 KB | — | the user guide's table of contents |
| [`guide/getting-started.md`](guide/getting-started.md), [`query.md`](guide/query.md), [`refactoring.md`](guide/refactoring.md), [`editing.md`](guide/editing.md), [`formatting.md`](guide/formatting.md), [`grammar.md`](guide/grammar.md) | guide | 37 KB | every `cli/command/*.hx` (`--help` is the flag reference) | install, the query commands, the span-splice refactorings, the insert / replace ops and JSON editing, `new` / `fmt` and the comment-loss guard, the grammar platform from a user's side |
| [`guide/lint.md`](guide/lint.md), [`lint-config.md`](guide/lint-config.md) | guide | 25 KB | `anyparse.query.cli.command.LintCommand`, `anyparse.check.LintConfig` | running, fixing, suppressing and reporting lint; every `apq.json` key |
| [`guide/lint/<category>.md`](guide/lint/) | guide | 490 KB | one section per rule of `Linter.builtins()` in that `RuleCategory`; `unit.check.RuleGuideTest` fails on a rule without a section or a section naming no rule | what each lint rule reports, fixes and refuses — the prose half of [`lint-rules.md`](lint-rules.md); each page links back to its category there |
| [`architecture.md`](architecture.md) | reference | 37 KB | `anyparse.macro.*` (the five passes), `anyparse.core.CoreIR` (the primitive list), `anyparse.core.Doc` / `Renderer` (the probe-family table lives HERE, the class points at it), `anyparse.runtime.*` | the full technical model: CoreIR, strategies, formats, runtime, writer, the two compilation modes |
| [`design-principles.md`](design-principles.md) | reference | 13 KB | the invariants code comments link to (§ 2 for RUN-scoped state) | each non-negotiable invariant with the pain point that motivates it |
| [`project-context.md`](project-context.md) | reference | 5 KB | — | the sections moved out of the root CLAUDE.md for the top-level session and planners: scope (what the project is NOT), strategic framing, current phase, architecture at a glance, session handoff, references, the parent/curator commands |
| [`typing-service.md`](typing-service.md) | reference | 9 KB | `anyparse.query.TypingService` / `QueryCache` / `DeclarationKey` (the API lives on the classes), `tools/src/dev/TyperConformance.hx` | the typing service: its API, the cache keys, invalidation, the conformance harness, where the later typer steps plug in |
| [`cross-family-contract.md`](cross-family-contract.md) | reference | 7 KB | (Phase 5+ family IRs — none yet) | the structural round-trip invariant between language families |
| [`strategies.md`](strategies.md) | reference | 31 KB | `anyparse.core.Strategy` (the member contract lives on the interface), `anyparse.macro.strategy.*` (each tag's argument forms live on the class), `unit.lowering.FmtFlagOwnershipTest` (reads the `@:fmt` inventory block from this file) | the strategy plugin picture: which tags each strategy owns and where its slots are consumed, the `@:fmt` inventory and ownership table, what a macro-module split has to pass |
| [`formats.md`](formats.md) | reference | 12 KB | `anyparse.format.Format` / `text.TextFormat` / `binary.BinaryFormat` (the member lists live on the interfaces), `JsonFormat`, `SExprFormat`, `ArFormat` | the format plugin picture: families, literals and policies, separate from schema; one class per format |
| [`haxe-format-config.md`](haxe-format-config.md) | reference | 40 KB | `HaxeFormatConfigLoader`, `HxFormat*Section` (the schema), `HxModuleWriteOptions` / `WriteOptions` (a knob's contract lives on its field; the table here is the index) | the `hxformat.json` values the Haxe writer accepts, per key, and why an unknown one is silent |
| [`testing.md`](testing.md) | reference | 129 KB | `testkit.TestDiscovery` / `MutationArms` / `ProseClaims` (registry contracts), `dev battery`, `dev mutation-check`, `dev mutation-arm`, `devkit.TmpLifecycle`, `tools/src/devkit` + `tools/src/dev` (`bin/dev.js`), `anyparse.check.haxe.oracle.OracleCache` / `OracleCoverage`, `LintFixSafePass` | the six test layers, the registries (pins → arms, claims, bases, dead-test guard), the battery, shards, parallel tracks, `resolutionRoots`, the jvm probe — what each proves and how to run it |
| [`cli-query-tool.md`](cli-query-tool.md) | reference | 86 KB | `anyparse.query.cli.CliRegistry` (the command list), every `cli/command/*.hx` (`--help` is the flag reference), `anyparse.query.Address` / `Selector` / `Pattern` / `Matcher`, `format/json/*` (the JSON schemas) | the `apq` contract: exit codes, every registered command with its synopsis and refusals, pattern / selector / addressing syntax, JSON schemas, the universalization invariant |
| [`lint-rules.md`](lint-rules.md) | reference | 30 KB | `anyparse.check.RuleIndex` renders it from `Linter.builtins()`; `unit.check.RuleCategoryTest` fails when the two disagree | GENERATED (`apq lint --list-rules --format markdown`): every lint rule by category, with its default and description — regenerate, never edit |
| [`release.md`](release.md) | reference | 8 KB | `.github/workflows/release.yml`, `.github/workflows/ci.yml`, `tools/src/dev/HaxelibPack.hx` (the haxelib package), `tools/src/dev/ReleaseNotes.hx` (the texts of a release), `tools/src/dev/Release.hx` (the steps), `.claude/workflows/release.yaml` (their order) | how to release a version to npm, haxelib and GitHub, with the workflow and by hand, the one-time first release, what each job of the workflow does, what to do when one fails |
| [`cli-query-phase0-queries.md`](cli-query-phase0-queries.md) | reference | 10 KB | `anyparse.query.Pattern` (the frozen v1 syntax) | the ten hand-written queries the v1 syntax was frozen against |
| [`cli-query-roadmap.md`](cli-query-roadmap.md) | roadmap | 13 KB | — | the phased delivery plan of the CLI (phases 1–4 shipped; target lines are the original plan) |
| [`roadmap.md`](roadmap.md) | roadmap | 17 KB | — | the platform's phases, deliverables and exit conditions |
| [`decisions.md`](decisions.md) | ledger | append-only | `tools/src/dev/Decision.hx` (`dev decision`, its only writer, `--commit` under the land lock; the `decisions` row of `dev slice-gate`) | one line per refuted hypothesis, naming the slice (older lines: the merge SHA) that holds the detail; too large to read whole — `grep -n` it |
| [`journal/testing-log.md`](journal/testing-log.md) | journal | 321 KB | — | every reading and campaign narrative `testing.md` condensed, verbatim, under its origin section |
| [`journal/cli-query-log.md`](journal/cli-query-log.md) | journal | 125 KB | — | every reading and narrative `cli-query-tool.md` condensed, verbatim, under its origin section |
| [`journal/architecture-log.md`](journal/architecture-log.md) | journal | 11 KB | — | what `architecture.md` condensed: the `#if` raw-region census, the CLI migration chronicle, the superseded CoreIR / strategy / runtime listings |
| [`journal/strategies-log.md`](journal/strategies-log.md) | journal | 26 KB | — | what `strategies.md` condensed: the `@:fmt` census readings and the module-split narrative, the original per-strategy prose |
| [`journal/formats-log.md`](journal/formats-log.md) | journal | 8 KB | — | what `formats.md` condensed: the verbatim interface listings and the inheritance example the code refuted |
| [`journal/haxe-format-config-log.md`](journal/haxe-format-config-log.md) | journal | 40 KB | — | what `haxe-format-config.md` condensed: the per-slice measurements behind each key, the original key table; plus the dated fork-vs-`apq fmt` convergence readings |
| [`journal/design-principles-log.md`](journal/design-principles-log.md) | journal | 3 KB | — | what `design-principles.md` condensed: the JVM-thread and process-fan-out readings |
| [`archive/roadmap-phase3-slices.md`](archive/roadmap-phase3-slices.md) | archive | 211 KB | — | the Phase 3 slice history, closed |
| [`archive/cli-query-phase5-slices.md`](archive/cli-query-phase5-slices.md) | archive | 96 KB | — | the CLI Phase 5 dogfood history, closed |

## Where a new sentence goes

- What a command or a lint rule does for its USER → `guide/` (a rule's prose → its section in `guide/lint/<category>.md`); never the root `README.md`, which only introduces the project and links here.
- A rule, a command, what a gate proves → the reference that owns the component; if a class doc already states it, link the class instead of restating. The split: an API's contract (what a class, field or handler does, its arguments, its refusals) lives in the code at the API; the architectural picture (how the pieces fit, the pipeline, the invariants, why) lives here. Where the two disagree, the code is the behaviour — fix the doc and put the refutation in `decisions.md`.
- A number, a duration, a tree SHA, a "measured on …" → the commit message, and the journal under the reference section it was taken for (`## From § <heading>`).
- "We tried X, measured Y, so no" → one line in `decisions.md`, appended by `node bin/dev.js decision --slice <ID> "<text>"` (never an edit of the file).
- What a release brings to its users → a section of the root `CHANGELOG.md`, written once, from the commits since the last tag, when the release is prepared ([`release.md`](release.md) § Cut a release by hand, step 2). A slice never edits that file; what it changed for a user goes in its commit message.
- A phase boundary → `roadmap.md`.
- A comment in code → an invariant, a contract, or a non-obvious "why", in one to three sentences; `doc-measurement-claim` and `doc-length` are the lint half of that rule (`cli-query-tool.md` § "The report-only rules that read comments").

The bullets above are row 5 of the order below; a piece of knowledge takes the FIRST row that fits (one lesson may split across rows):

1. **A check a tool, hook, lint rule or gate can hold** → a queue line against the tool's owner; a stop-gap prose rule names that line. A lint finding that is by design → the baseline or suppression in `apq.json` / `apqlint.json`, never memory.
2. **How a flow routes, its order, or a rule needed at ONE process moment** → the workflow prompt that runs at that moment (`.claude/workflows/`).
3. **True across projects** (a gotcha, a tool's behaviour, a process habit) → a skill, not this repo.
4. **True of this project and every agent obeys it at every command** (an invariant, a command, a prohibition) → `CLAUDE.md`: a rule change there carries the user's quote and a declared touch, and stays inside its byte budget.
5. **Project knowledge read on demand** → the bullets above.
6. **A call of the user** (taste, scope, a prohibition, a long-term goal) → the project's decision home: memory taste-call files (`feedback_*.md`, `project_*.md`) and `.claude/workflows/lib/principles.md` (the maintainer's standing principles), with the user's quote and date; a superseded value is marked, not deleted.
7. **None of the above** (not findable in the tree; only on the user's ask, or an un-findable fact) → project memory: one file, one index line in `MEMORY.md`, and a `why-memory:` line saying why no row above fits.

Never in memory: the status of work (what shipped, what is next — the commit message, the journal and the queue hold it), anything a tool or workflow already enforces, a designed lint finding, an optimization log.

Which memory directory: knowledge for operating anyparse (its commands, its owner's calls) → the anyparse project's memory dir; knowledge for developing the workflow engine → the engine's own memory dir.
