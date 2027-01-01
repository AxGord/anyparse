# COMPREHENSION-EARLY-RETURN-GUARD

Branch: the slice worktree's branch, tip 61b5c4c51e94e717a291373b88dfab4380544c84, base ac223b9f6, porcelain empty.
Gate: slice-gate: PASS in 4025s (49 arms killed, suite 3808 tests 0F 0E on the impact set, lint 0 new, kits 7 passed, fmt 0).
Skipped by the gate: corpus (the impact suite ran no corpus case), infra4, scrub, frozen (none configured on this machine), workflows, decisions.

## What the rule does now
A loop body folds when an else-less `if` ahead of its push leaves the function on every path by a `return` or a `throw` (LeaveScan.leaves). The guard is copied as written, and only the push becomes the value. It folds ahead of a bare push, an else-less `if (c) out.push(e);` and a switch ending, and beside `final` locals and `continue` guards. A braced branch may run statements before its exit.

## Green rows of the line
(a) the structureLiteral shape folds: testAReturnGuardStaysAsWritten. That the compiler accepts it under Strict is held by the lint-fix kit row prefer-comprehension-leaving-guard (compiled and run before and after, same output).
(b) a guard reading the array stays unflagged: testAReturnGuardReadingTheArrayIsDeclined.
(c) a guard returning the array stays unflagged: testAGuardReturningTheArrayIsDeclined (also one that pushes to it before leaving).
Second site, the CallbackOutParam `handed` shape: testAReturnGuardAheadOfAConditionalPushFolds.

## What it does not do
- A leaving guard inside an arm of a switch declines: the arm is typed as a value of its own, and Haxe refuses the local the guard narrowed. This costs arms whose value was never nullable. Worker's call, not the user's.
- A guard with an `else`, an `if` that may go on to the push, one holding a loop jump, an exit after the push, and a comment inside the guard decline.
- A Map fill with any second statement declines, as before.

## Mechanism
The refusing gate was ComprehensionFills.keptStatementText. 147 findings became 275 over src, test and tools/src. Folding the whole tree in a scratch copy found the switch-arm problem; after the decline its three typechecks are clean. The suite was not run on that copy.

## Beyond the line's touches
docs/guide/lint/loops.md, test/probes/lint-fix/kit.json (one new row, no other row moved), the arms document (6 arms), PreferComprehensionSwitchBodyTest (2 tests). keptBlock's own loop was a new finding and is folded by the rule's --fix.

## Open
- 274 loops remain reported; folding them is a sweep of its own (lessons).
- Found, not fixed: the `continue` guard in a switch arm has the same null-safety problem on the base engine (lessons, reproduced).
- The commit's trailers are Claude-Session and then, last, the Co-Authored-By line the parent asked for.

reuse: ComprehensionFills.isLeavingGuard: may this if stand ahead of the push because it leaves the function → `apq owner "how a guard that leaves the function is read" src tools/src --limit 3` top hit LeaveScan → called (LeaveScan.leaves on the then-branch); the new predicate adds only the if-kind and no-else tests around it.
