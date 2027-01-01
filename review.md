session 08ac027a

Verdict: FIXES

Fix list:
1. src/anyparse/check/common/literals/FoldStringLiterals.hx, FnMember:plan / unwrapped / settle / narrowed: an over-long LATER line of the source is lost when the first piece already stands cut behind its head (base reports and cuts it, the tip is silent). Shape: `<head>, 'w100 … w106 '` / `+ 'w107 … w129'); // why it is as long as it is here` (source line 163 wide): base makes 1 edit and ends under 140, the tip makes 0 edits with 0 findings. Cause, read in the code: the first fill (both budgets wide) grows the first piece, so it differs from `current` and `unwrapped` returns it at once; `settle` then cuts the head back to the source's own boundary, where nothing is added, so `plan` returns null on `SameItems.of(settled.groups, decomposition.current)`. The source's over-long later line is unchanged, hence never in `width.added`. Restore the base's report: when `settle` comes back to the source's own boundaries while the region is over-long, price the later pieces narrower (the retry `unwrapped` already makes for a fill equal to the source, or better by what the source's later line runs over), and keep the later pieces wide when none of their lines runs over. Accept on the four rows of <logs>/probe-additions.json (FOLD-M4two, FOLD-M3cut, FOLD-M2comment, FOLD-M5flat): no line past 140 after --fix, as on the base. FOLD-M5flat has no hanging call at all: a plain `final m: String = '<long>' + bar('a', 'b') + '<long>'; // comment`.
2. test/unit/check/common/literals/FoldStringLiteralsHangingPieceTest.hx: add a test for item 1 with its @:killer arm: a source already cut once behind HANGING_HEAD whose later line runs over by its trailing comment is reported and fixed to lines within the limit, and the plain-declaration shape of FOLD-M5flat too. testAnOverLongLaterLineOfTheSourceIsCut covers only a source whose fill equals it from the start (a bare `f('b')` head), so it does not see the loss.
3. src/anyparse/check/common/literals/FoldStringLiterals.hx, FnMember:narrowed: a later piece that is a bare operand is matched as a substring of the hanging line, so the head's overflow narrows every later piece. This is the report's 'least sure' point, and its reasoning (such operands nearly always carry a quote) does not hold for a plain name: HANGING_HEAD with `isPlainHead(name, a, b)` and the last argument `'<w100..w172>${name}'`, or the same text opening with `${name}`. The final text needs 2 edits and 3 passes and keeps a surplus short last piece (36 columns) where the same literal without the collision takes 1 edit and ends on one piece fewer. Count a later piece only where it stands as a piece (after its `+`), not anywhere in the line; that also answers the piece equal to the first one. Add a test.
4. src/anyparse/check/common/literals/FoldStringLiterals.hx, FnMember:joinGroups: drop the two blank lines left where the `widest` variable and its update stood.
5. [report] The `Does` / `Does NOT do` lists: state what the final form does with an over-long later line behind an already cut first piece (item 1), and replace the claim that bare operands nearly always carry a quote by what item 3 ends with.

Axes:
1. Correctness: the line's shape is fixed (ladder on the base, one cut and wide pieces on the tip). The 480-call claim is reproduced with the worker's gen2.py: base 468 edits in 3 passes, tip 432 edits in 2 passes, 0 lines past 140 and 0 findings left with both. My own 700 random files: 78 differ, total lines 12406 to 12193, a second --fix edits nothing with either engine, but 3 files (F453, F625, F655) keep a line past 140 (by 28, 41 and 28) that the base had cut, each with a trailing comment; that is item 1. Item 3 is never worse than the base, which makes the full ladder there.
2. Reuse: no owner found for Budget, narrowed, overflow, longest; displayWidth is the rule's own. No item.
3. Tests: the 7 new arms are KILLED in arms.log; no survivor in FoldStringLiterals in mutation-auto.log (the survivors looked at are dev.*). One property has no test: item 2.
4. Waivers: none in the table.
5. Prose: no measurement in the comments, no decisions line; the sentence in docs/guide/lint/literals.md matches the code.
6. Design: judged plan, unwrapped, settle, narrowed, overflow, longest, fill, joinGroups, the typedefs Budget, Plan, Rendered, and every member of FoldStringLiteralsHangingPieceTest plus fixedText in its base. No shape of principle 10. Items 3 and 4 only.
7. Report: the gap of item 1 is not in `Does NOT do`; item 5.

Readings: probe kit lint-fix on the worktree engine with --compile: `0 of 170 invocations deviate, 0 known-defect row(s) moved`. Parity not run: the slice touches neither src/anyparse/query/cli nor a command.
Not verified: the width-90 comparison (41928 against 41902 lines, 4 passes against 5) and the corpus, which the land runs.
pre-existing: none found.

<!-- verdict FIXES -->
<!-- reviewed-tip f6a8d08bfd0a27826a0aee6654878fd68db28000 -->
