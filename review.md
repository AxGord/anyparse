session 789e0668

VERDICT: MERGE. No fix items.
Reviewed: ac223b9f65e1ddac2b2c07e691f181dd403d6fea...61b5c4c51e94e717a291373b88dfab4380544c84

1. Correctness: holds.
- The refusing gate was ComprehensionFills.keptStatementText, as the report says.
- Census re-run over src, test and tools/src: base 147, tip 274, and none of the base findings is lost at tip. The report's 275 is the rule before keptBlock's own loop was folded; I did not re-measure it. Both loops the user named are reported at tip: HaxeConstructs.structureLiteral (482:3) and the CallbackOutParam `handed` loop (382:4).
- Own Strict probes, run on interp before and after --fix with the same output: a guard ahead of a switch ending whose arms use the narrowed local, a loop inside an if and inside a switch arm around it, an unannotated array, a while loop, nested for, a guard whose branch is if/else with both sides leaving, continue and return guards mixed (also with the narrowing local after the continue guard), a void return, a loop inside a closure. A later --all --fix on that file (no oracle, so risky fixes stayed off) also kept the output.
- Declined as they should be: a guard reading the array through string interpolation, returning the array or the inner array of a nested build, conditional compilation in the guard or around it, try/catch around the return, a return only inside a lambda.
- The switch-arm decline is real: the hand-folded form is refused by Haxe under Strict (`Cannot pass nullable value to not-nullable argument "x" of function "push"`).
- Whole-tree fold repeated in a scratch copy (284 edits, 194 files): test-js-check, apq-js-check and dev-check exit 0 with no error. I also built that copy's test.js and ran unit.check.common.loops, .control, .design and unit.grammar.haxe.query: 15321 assertions, 0 failures, 0 errors. The full suite on the folded copy was not run.
2. Reuse: LeaveScan.leaves is the right owner and is called. The report does not mention that SwitchChain.guardRungs spells the same `else-less if whose branch leaves` test inline; see follow-up. No fix item: there was no callable owner for it, and sharing it edits untouched code.
3. Tests: the six new arms are KILLED in arms.log, each by the pins that name it. No generated mutant survived in keptStatementText, armEdits or isLeavingGuard (3 in isLeavingGuard did not compile). The gate reports survivors only in other members; I did not judge those.
4. Waivers: no `allowed:` row in the gate table.
5. Prose: no measurements in the new comments; docs/decisions.md untouched.
6. Design: judged keptBlock, switchText (doc only), keptStatementText, armEdits, isLeavingGuard, the `leave` seam with readSeams, and the new tests. No shape of principle 10.
7. Report: carries its exclusions; they match the diff.

Readings
- kit lint-fix with --compile, tip engine: `probe: 0 of 171 invocations deviate, 0 known-defect row(s) moved`.
- parity: not run; the slice touches no command and nothing under src/anyparse/query/cli.
- gate: PASS in 4025s. The corpus row was skipped and the suite row ran the impact set only; both are left to the land.

pre-existing:
- A `continue` guard that narrows a local inside a switch arm still folds into code Strict null safety refuses. Reproduced on the base engine and at tip, same error. The worker recorded it as PREFER-COMPREHENSION-ARM-CONTINUE-GUARD-NULL-SAFETY; the row is in probe-additions.json.

follow-up:
- LEAVING-GUARD-ONE-PREDICATE: one predicate beside LeaveScan.leaves for `else-less if whose branch leaves`, called by ComprehensionFills.isLeavingGuard and SwitchChain.guardRungs.

<!-- verdict MERGE -->
<!-- reviewed-tip 61b5c4c51e94e717a291373b88dfab4380544c84 -->
