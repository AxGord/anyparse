## Standing principles of the slice workflows (the maintainer's decisions; they go into the brief of every slice, never re-asked)

1. **The work is done by apq, not by hand.** Introducing `import.hx` = `hoist-common-import --fix` + `redundant-import --fix`; L0+ =
   `apq move-member`/`patch`; moving modules = `apq move`. A refusal or a corruption by an op is a TOOL DEFECT, fixed in the op
   (in the slice or as a backlog line); working around it by hand or with a python script is forbidden. The exit of an
   introduction: 0 manual edits in the diff.
2. The hoist threshold: an import in ≥ 50 % of a folder's files; the value lives in `apqlint.json`, not in a constant. Provisional —
   revisited by the readings.
3. `test/` is in scope from the start.
4. `using` in `import.hx` — only `StringTools` and `Lambda` (an allow-list in the rule's config); a project's own `using` stay explicit.
5. Nested `import.hx` are allowed; the threshold counts what the parent folder already inherits.
6. **Generalise**: ambient imports are not a Haxe special case (C# `global using`, Kotlin default imports, Rust/Scala prelude) → a seam in
   `GrammarPlugin`; no literals `'import.hx'` / Haxe kinds in `anyparse.query` / `anyparse.check` (invariant 4). No
   process-scoped caches (invariant 1): the chain of ambient files is RUN-scoped.
7. Types extracted from a scan are the scan's PUBLIC API, without `@:access`; the existing scans are not renamed; no package-wildcard
   imports; the L3 level is the maintainer's decision after a recount of its price on the current tree.
8. The earlier principles stay: a comment = an invariant / a contract / a "why", no numbers and no SHAs; a refuted hypothesis → one
   line of `docs/decisions.md`; a refactor does not change behaviour (suite Δ0 except the added tests, corpus Δ0, the linter's findings
   on `src` + `test` and on a sibling tree identical by name, fmt 0); a `control` pin carries a `@:killer` arm; NEVER PUSH; trees outside
   the repo are read-only; do not edit `~/.claude/skills/**`, `.claude/hooks/*` or the root `CLAUDE.md` (put the text in the report).
9. **Text with a syntax is not parsed by hand** (the maintainer, 2026-11-08: "if the agents do not start using this idea, we will write parsers forever"; 2026-12-14: any language can be described, and quickly): a char loop, indexOf/split or keyword test over source code, a shell command line, a config or a DSL to find what a construct is or where it ends is parsing outside the engine, whether or not anyparse has a grammar for that language yet. Read the AST node or grammar declaration that knows it; when none does, declare the construct in a grammar (a language with no grammar gets a new grammar package) and generate the reader. The writer of a grammar is generated too (`Build.buildWriter`): a hand switch re-spelling the grammar's leads, trails and literals is the same defect; a form the writer macro cannot emit yet is a macro addition. A queue line or brief cannot grant an exception; if one seems to, stop and ask.
10. **Design of new code** (the maintainer, 2026-12-04: a design defect found by reading landed code means the work is done twice). None of
   these in a function you add or change; read it whole before you hand it over. The reviewer returns each as a FIXES item (axis 6 of
   `reviewer-brief.md`). In brackets the lint rule that holds the item: once it is on (`apq lint --list-rules <file>`) it owns what it
   reports, and the item keeps only what the rule leaves silent.
   - runtime reflection (`Reflect` / `Type`) [`avoid-reflection`], or a constructor or kind name held as a string outside its owner [`node-kind-literal`];
   - `Any` / `Dynamic` / `cast` where the type is knowable [`avoid-any`, `avoid-dynamic`; `cast`: no rule];
   - text with a syntax read or written by hand (item 9): a char diff, a regex over code, hand tokenizing [`hand-source-scanner`];
   - a hand predicate (a character class, a path test) that a shared helper answers [`prefer-helper`];
   - a function past 7 parameters that a context type would carry [`max-parameters`];
   - accumulate-then-return where an expression (a switch, a comprehension) is the value [`prefer-comprehension`, `join-array-pushes`];
   - a copy of an existing defect pattern: code already in the tree is no precedent for it [no rule].

   A comment that justifies such a shape ("reflective by design") is no defence: the defect stands unless the queue line names it as
   accepted, and item 9 takes no exception at all.
