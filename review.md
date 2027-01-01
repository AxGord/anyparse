session 739d90ee (fix round 1 of session 0a2da9a2)

Verdict: MERGE. All nine items of the first list are done; no new finding in the fix diff.

Items re-checked
1. leftLineOf asks CondRegionScan.opaqueCondRegions for every statement between. Nest.hx on the tip engine: 0 edits, file byte-identical (the previous tip moved the declaration and changed the js output).
2. testUnbalancedRegionInsideAStatementBetweenKeepsTheDeclaration is new; its arm M-JDA-NESTED-REGION cuts back to the kind-only test and is KILLED. M-JDA-UNBALANCED-REGION is re-run and KILLED.
3. Kit row JDA1 is there with the fixture verbatim.
4, 5. The commit message and the report now say that the base lost the comment after the name and refused the file elsewhere.
6, 7, 8. The anonymous-structure exclusion stands in the report, the guide and the doc of bareSingleDeclaration, and testBareSingleDeclaration holds it with its contrast `Null<{a:Int}>`.
9. Both blank lines are gone.

Axes
1. Correctness: the first round could not prove equal behaviour itself, since its large fixture overflowed the haxe interpreter untouched. Done now on a smaller js program (/home/user/.wt/anyparse/JOIN-DECLARATION-ASSIGNMENT-APART-logs/review-probe/run/Beh.orig: a guard that returns, two declarations, a pair nested in an r-value, a loop with `continue`, a function literal, a field of the same name): 22 edits by join-declaration-assignment, prefer-final and prefer-local-function, 13 printed lines identical before and after. Earlier fixtures re-run: counts as before, except that a nested unbalanced region that was harmless (RCond4) is now silent, the safe miss item 1 accepted.
2. Reuse: the subtree walk is the owner's, called.
3. Tests: 9 arms run, 9 killed; 18 more killed at the last gate. mutation-auto: 0 accepted; its 65 survivors were not re-read one by one, the report places them outside this slice.
4. Waivers: none.
5. Prose: no measurements in comments, no decisions line.
6. Design: judged leftLineOf, both readSeams, bareSingleDeclaration and the two changed tests. Nothing found. The four named skills are not installed here; judged by principles.md and CLAUDE.md.
7. Report: the exclusions are complete for what I probed.

Readings: gate PASS in 3964s on da9ed76df. Kit lint-fix, re-run by me with --compile: `0 of 171 invocations deviate, 0 known-defect row(s) moved`; the other kits by the gate's row (7 kits, 1084 invocations). Parity not run: nothing of src/anyparse/query/cli is touched. Not run: whole suite, corpus (left to the land), a lint with the oracle.

Not a fix item, wording only: the commit message says the base refused the whole file for a comment inside the type annotation. That holds right after the colon (`var x: /* c */ Int`). Deeper in the type (`Map</* key */ Int, Int>`, a function type's parameter) the base reported the pair and its fix wrote nothing, with no refusal printed. The tip is silent on all of them.

pre-existing:
- prefer-local-function --fix writes code that does not compile: `final h = () -> for (i in 0...n) g(i);` becomes `function h() return for (i in 0...n) g(i);;` and haxe answers `Expected }`. Same on the base engine.

follow-up:
- JOIN-DECLARATION-ANON-STRUCT: let bareSingleDeclaration tell the children of a structure type from an initializer and a second declarator, so that `var x:{a:Int}; x = e;` joins.

Both were already sent as lessons by the first round, under the same ids.

<!-- verdict MERGE -->
<!-- reviewed-tip da9ed76dff5503572e5003f0083cd39265e6b362 -->
