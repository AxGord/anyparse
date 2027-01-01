session 76db7600
VERDICT: MERGE (fix round 1, tip 50df4c7b264417447179a50660603b5e037b5738, compared with the reviewed 907329bbf by git range-diff)

The earlier list
1. Fixed. SimplifyBooleanReturnChain.context reads ctrl.blockKinds() plus ShapeVocab.switchArmKinds(shape). On my probe `case 2: if (a) return true; return if (b) false else if (c) false else true;` gives one finding on the guard and folds to `return a || !b && !c;`; a pure guard run in a `case` and in a `default` arm folds too. The class doc names both seams.
2. Fixed. testRunInASwitchArm covers a case body, a default body, a pure guard run and two arms not joined; its arm M-RETURN-CHAIN-ARMS-UNREAD reads KILLED in arms.log.
3. Fixed. Row simplify-boolean-return-chain-run in test/probes/lint-fix: the fixed program compiles and prints the same.
4. Fixed. The guide says where a run is read and what stays apart directly inside a `#if` region; testGuardDirectlyInARegionLeftOutOfTheRun holds the sentence.
5. Fixed. The report's `does NOT` part names the region.

Axes
1 Correctness: the fix diff does what it says; no new deviation found.
2 Reuse: the switch arms come from the existing ShapeVocab.switchArmKinds.
3 Tests: the new control pin is killed by its arm; mutation-auto shows 0 survivors in the slice's members. The five mutants of Linter.withoutSuperseded are again HUNG before the first test, judged by no test, and the report says so; two hand arms hold the member.
4 Waivers: none.
5 Prose: no measurements in the new comments. Not worth a round: the class doc's `Any other unset seam makes the check a no-op` is loose for switchArmKinds, which when unset only leaves the arms unread.
6 Design: judged context and the two new tests; nothing found.
7 Report: matches the diff and the gate table.

Readings
kit lint-fix with --compile: `probe: 0 of 171 invocations deviate, 0 known-defect row(s) moved`.
parity: not run; the slice touches no command.

pre-existing: guards directly inside a `#if` region are not joined with their closing return, a pure guard run included (the base reports nothing there either); filed as a lesson.
pre-existing: the comment of `if (a) return true; // first` before `return !b;` is lost by simplify-boolean-ternary's fix, isolated now: prefer-ternary-return alone keeps it in the ternary. That is the worker's lesson BOOLEAN-TERNARY-FIX-DROPS-COMMENT, so no second record.

Not run here: suite, gate, arms and the jvm round trip. The gate's suite row ran the classes this round reaches and kept the rest from the earlier green gate, by the worker's report; I did not check that selection.

<!-- verdict MERGE -->
<!-- reviewed-tip 50df4c7b264417447179a50660603b5e037b5738 -->
