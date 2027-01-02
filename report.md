branch: the worktree's slice branch, tip 4d4c129b8cb520c84ce2bb4bb6878a15760312dc, one commit on main 6ce46fe12, porcelain empty. Fix round for the review of c67d89a27.
gate: slice-gate PASS in 7118s (third gate of this round). Skipped: infra4, scrub (none configured), frozen (none recorded), workflows (no workflow file changed), arms (81 killed at the round's earlier gates, untouched since).

Fix list:
1 done. An occurrence under a static local refuses the group. Test testAStaticLocalStays, arm M-LITERAL-HOIST-STATIC-LOCAL.
2 done. A class whose static-init function or static local makes a call or an allocation refuses the group. ConstantDemandScan.runsCode and staticInitRunsCode are static now and take the shape; the new runsCodeBeforeStatics asks them of a whole type. inline-constant calls the same two and reports what it did. Two tests, arms M-LITERAL-HOIST-EARLY-CODE, M-DEMAND-EARLY-INIT, M-DEMAND-EARLY-STATIC-LOCAL.
3 done. A one-character literal spells no name. Test testAOneCharacterLiteralStays, arm M-LITERAL-HOIST-ONE-CHARACTER.
4 done. Kit rows SLD1 (StatLoc), SLD2 (InitCall), SLD3 (StatCall), all `compiles` and `sameRun` true. SLD2 compiles to js and runs in node, since interp prints the right values for the broken form too.
5 done: Groups.push. 6 done: ScanCtx holds `seams`. 7 done: class doc. 8 done: guide.
9 below. 10 done: 1616 of 5061 in the message and here.

What ships: `string-literal-dup` has a safe `fix`. It declares one `private static final` after the class's opening brace (the member `extract-constant` builds) and reads it at every occurrence. Name: the literal's words in UPPER_SNAKE, at most four, accepted by the project's constant naming rule.

Does NOT fix, with the reason in declineReason:
- a text that spells no such name, or is one character long
- a name spelled elsewhere in the file, spelled by an earlier reported literal, or not provably absent from the supertypes
- occurrences not all in one class, a class that takes no static (`@:generic`), a class body with no single opening brace (a header with `#if`)
- a value a final field already holds: it is not read from that field, the finding says to do so
- an occurrence in a macro reification, a macro or target-code argument, a parameter default, an inline initializer, `__init__`, a static local
- any literal of a class whose `__init__` or static local makes a call, even a harmless one such as `trace`
Not seen (bound, in the class doc and the guide): a read through a function inside a static-init cycle between classes (the compiler warns, WStaticInitOrder) or from the `__init__` of another class. The class doc also names a property getter run by such early code.

Real entry: the Codegen repro on a scratch copy of this tip, oracle on: 11 edits, SOURCE / KEYWORD / INPUT declared, no issue left. The kernel killed one process for lack of memory during that run, so I typechecked the result apart: test-js-check, apq-js-check and dev-check exit 0.
Census on a copy of this round's tree before its last two syncs with main: 1616 of 5061 findings hoisted in 525 files, the three builds typecheck. Declined: 2152 no name, 1046 not one class, 146 macro or intrinsic argument, 101 others. The suite was not run on the hoisted tree.

Gate rounds: 1 failed on two mutation survivors in InlineConstant.runsCodeInStaticInit, a function this round edited; answered by testEarlierPlainInitializerDoesNotHoldString (arm M-INLSTR-EARLIER-PLAIN-INIT). 2 failed on unit.dev.CheckStepMutantsTest, which came from main 61da1dd30 and was red on the base suite too; main fixed it in c0b494aa0. 3 passed. The 65 survivors the passing row counts are all in dev.Battery.impactSuite, dev.CloudResult.collectProbes and dev.SliceGate.suiteOutcome, which the slice does not touch. No mutant-accept, no --allow.

For the owner's look: the fix is SAFE, so it also runs on `--write --fix` and in the gate's autofix of touched files.

reuse: see the reuse key. open items: none.
