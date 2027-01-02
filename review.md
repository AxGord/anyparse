session 7cbebe6c

Verdict: MERGE. Tip 4d4c129b8cb520c84ce2bb4bb6878a15760312dc, base 6ce46fe122541bd93147f1dccfa9cee87ae5cd6f. Round 2, a re-check of the fix list of session 285ee23d (tip c67d89a27) against the fix diff. No fix items.

The ten items:

1. Static local: done. Re-run with the tip's engine: 0 edits, and the program still prints `foobar` on js. Test testAStaticLocalStays covers a multi-binding declaration too.
2. Code that runs before the constants: done. The `__init__` and static-local fixtures get 0 edits and print the same as before on js. Two shapes I added also get 0 edits and run right: a static local with two bindings inside a lambda, and an `__init__` under `#if js`. The predicate is shared: `ConstantDemandScan.runsCode` and `staticInitRunsCode` are static, and `runsCodeBeforeStatics` is the one new question.
3. One-character literal: done. 0 edits with `minLength: 1`.
4. Kit rows SLD1, SLD2, SLD3: done, `compiles` and `sameRun` true. SLD2 compiles to js, where the broken form fails; interp would hide it.
5. `Groups.push` in `collect`: done.
6. `ScanCtx` holds `seams`: done.
7. Class doc: done. The bound is stated. The static-init cycle fixture (Cyc2) is still hoisted and prints null, as the doc and the guide say; the compiler warns there.
8. Guide: done.
9. Report: done. It also names the class refused for a harmless call such as `trace`.
10. Census pair: 1616 of 5061 in both the commit message and the report.

Axes:

1. Correctness: no finding. What I did not re-run, so it rests on the worker's reading: the Codegen repro with the oracle, and the census with its three typechecks. By the report, the census tree predates the last two syncs with main, and the suite was not run on the hoisted tree.
2. Reuse: no finding. No second copy of the init-order predicate.
3. Tests: the gate's arms row was skipped because 81 arms were killed at the round's earlier gates and are untouched since; the six new arms of this round are listed in arms-killed.txt. mutation-auto: 0 survivors in every member I checked of RepeatedLiteralHoist, StringLiteralDup, InlineConstant and ConstantDemandScan. By the report, the 65 survivors are in dev.Battery, dev.CloudResult and dev.SliceGate, which the slice does not touch.
4. Waivers: none in the gate table.
5. Prose: no finding.
6. Design: judged in this round: RepeatedLiteralHoist (hoist, constantName, positionRefusal), StringLiteralDup (fix, scanCtx, collect, run), ConstantDemandScan (new, of, runsCode, staticInitRunsCode, runsCodeBeforeStatics), InlineConstant (the changed hunks of run and scanContainer, and runsCodeInStaticInit), and the new tests. No finding. InlineConstant also loses `inline` on three String constants, which is what its own rule asks. The skill `preferences-haxe` is not installed on this machine, so its rules were not applied.
7. Report: the exclusions are complete for the gates in the diff.

Readings: `parity: 0 of 146 invocations differ`. Kit lint-fix: `0 of 173 invocations deviate, 0 known-defect row(s) moved`. The other kits were not re-run by me; the gate's kits row passed 7 kits, 1086 invocations.

pre-existing, neither a fix item:
- `inline-constant --fix` can drop `inline` from a String constant that a static local's call reads before it is set. The worker found it and recorded it in lessons.json (INLINE-CONSTANT-DROPS-INLINE-UNDER-A-STATIC-LOCAL-CALL). I did not reproduce it.
- `lint --fix` prints no decline reason when a run makes 0 edits, unless verbose. Recorded as a lesson in session 285ee23d.

For the owner's look: the fix is SAFE, so it also runs on `--write --fix`. Names are mechanical (`'A.hx'` becomes `A_HX`).

<!-- verdict MERGE -->
<!-- reviewed-tip 4d4c129b8cb520c84ce2bb4bb6878a15760312dc -->
