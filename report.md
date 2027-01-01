Slice BOOL-RETURN-CHAIN-READS-IF-EXPR-TAIL, review fix round 1
Branch: the worktree's slice branch; tip 50df4c7b264417447179a50660603b5e037b5738; base ac223b9f65e1ddac2b2c07e691f181dd403d6fea; porcelain clean; 10 files.
Gate: slice-gate PASS in 5908s. Lint 0 new; corpus 671 pass; kits 1084 invocations.
- suite: the row reads `whole suite` and 5460 tests because its text is clipped. It ran the 310 classes this round reaches, green; the other 1698 selected classes were kept by the gate from the previous green gate of this slice; 46 tooling classes are left to post-land.
- arms: 7 run and killed, 42 kept as killed at the last gate. mutation-auto: 0 survivors in the slice's own members; the 65 counted are proof candidates in dev.Battery, dev.CloudResult and dev.SliceGate, which do not fail the row.
- Skipped: infra4, scrub, frozen (not configured here), workflows and decisions (untouched). jvm is compile-only.

Review list
1. Done: `context` reads blockKinds plus ShapeVocab.switchArmKinds, so a run in a `case` or `default` body is one finding on its first statement and folds whole. Class doc corrected.
2. Done: testRunInASwitchArm (control, arm M-RETURN-CHAIN-ARMS-UNREAD, killed): case body, default body, a pure guard run in an arm, and guards of one arm not joined with the next arm's return.
3. Done: lint-fix kit row simplify-boolean-return-chain-run, with your fixture and a Main.hx added so that the kit also runs the program after the fix. 0 of 171 deviate; no other row's record changed.
4. Done: the guide says where a run is read and what happens directly inside a `#if` region; testGuardDirectlyInARegionLeftOutOfTheRun holds it.
5. Done below.

The rule simplify-boolean-return-chain
- does: read, in a block or a switch arm, a run of `if (c) return true/false;` guards (none or more) closed by a returned literal, or by a returned if-expression / ternary chain of boolean literals; also such a chain alone with two or more conditions, parentheses ignored, in an expression body or an unbraced branch too. It writes one `return` through reduceBooleanGuardChain.
- does: give ONE finding for the run, on its first statement. prefer-ternary-return, prefer-ternary-expression, simplify-boolean-ternary, prefer-if-expression-chain and invert-negated-if-else are silent on the pieces of a reported run, and speak again where this rule is off, suppressed or silent.
- does NOT: join guards directly inside a `#if` region with the closing return (the region is one flat list of its branches; only the returned chain alone is reported there, on its own return); take a chain with a non-literal value or without a final else; take one condition alone; fix a run with a comment inside the replaced text (reported, fix declined); retry the tail alone when the null-safety gate refuses the whole run; read the chain outside a `return`.

Shared change outside the line's declared touches: Violation.covers (Check.hx), Linter.withoutSuperseded, the doc of BooleanLogic.reduceBooleanGuardChain, docs/guide/lint/control.md, three arm documents, the lint-fix kit.
Mechanism: right; see the kit row, 3 findings and 3 whole folds where the base engine reports nothing (the base reading is the reviewer's).
Weak point: five generated mutants of Linter.withoutSuperseded are counted as killed but no test judged them (the process driver died before the first test, in all three gates). Two hand arms hold that member.
Open items: the chain outside a `return`; the `#if` region; the tail alone after a null-safety refusal.
Lessons: the comment dropped by simplify-boolean-ternary's fix; a dead mutant track counted as a kill; the suite row's clipped note.

reuse: SimplifyBooleanReturnChain.spineOf: 'the conditions and values down the else spine of a conditional expression' -> top hits WriteSites, IfExpressionChain -> new: WriteSites is about writes, and the IfExpressionChain collectors gather finding sites for the chain rules and not the condition/value pairs of one value with parentheses peeled; spineOf is built on BranchChain.hasElse/thenOf/elseBranch and BoolExprShape.unwrapParens
SimplifyBooleanReturnChain.pushChain, makeChain (rewritten), typedef Spine, MIN_CONDITIONS: 'what does a returned chain of boolean literals reduce to' -> SimplifyBooleanTernary.reduce -> new: that one reduces a single ternary; the reduction here stays BooleanLogicSupport.reduceBooleanGuardChain, called and not copied
SimplifyBooleanReturnChain.supersedes: 'which other rules' findings does this finding replace' -> LintScope, ExcludedScope -> new: both are scope questions; this implements the existing Check.Supersedes, read by the existing Linter.withoutSuperseded
Violation.covers: optional field, new: a finding had no way to name further offsets it answers for
Fix round: no function or type added; switch arms come from the existing ShapeVocab.switchArmKinds, called
