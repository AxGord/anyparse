JOIN-DECLARATION-ASSIGNMENT-APART, review fix round 1

branch batch/hxqb-JOIN-DECLARATION-ASSIGNMENT-APART, tip da9ed76dff5503572e5003f0083cd39265e6b362, base 10936ab9e6bcec0eeb44c12e524513a5e4f9ba0b (main moved, synced), porcelain empty.
Gate: slice-gate PASS in 3964s.

Fix list:
1. done: leftLineOf asks CondRegionScan.opaqueCondRegions for every statement between, so a nested unbalanced region keeps the declaration. Nest.hx: 0 edits, file byte-identical.
2. done as a test of its own beside the named one, testUnbalancedRegionInsideAStatementBetweenKeepsTheDeclaration, with arm M-JDA-NESTED-REGION (the top-level-only test as the cut).
3. done: kit row JDA1 in lint-fix, Nest.hx verbatim; its compile check is a js build.
4, 5. done: the earlier report was wrong. Re-run on main's engine: `var x /* c */:Int; x = 1;` was fixed and the comment silently LOST; `var /* c */ x:Int` and `var x: /* c */ Int` made the fix refuse the whole file. All three are silent now.
6, 7, 8. done: the anonymous-structure exclusion stands below, in the guide and in the doc of bareSingleDeclaration, and testBareSingleDeclaration holds it.
9. done: both stray blank lines are gone.

Does: join-declaration-assignment moves a bare declaration down to its first plain `name = e;` in the same statement list and joins the two there. prefer-final then makes it final. Two declarations moved in one run keep working.

Does NOT, and why:
- a statement on the way spells the name (read, write, closure, local function, string, interpolation, reification, second binding, object-literal key). The scan reads text, so an object-literal key is a false refusal. A member access and a comment do not count.
- a statement between is or holds an unbalanced #if region: it can close the scope. A harmless nested one is refused too.
- the declaration shares its line, or a comment is on it or leads it.
- a comment inside the rewritten assignment or declaration: the built declaration cannot hold it.
- the r-value reads the name.
- the declaration is typed by a bare anonymous structure (`var x:{a:Int};`), adjacent or apart, as on the base: its fields are children of the declaration. `Null<{a:Int}>` and function types join.
- a pair in two branches, or directly under a case label: silent as before.

ADJACENT pairs that no longer join: `x = macro f($x)`, and a comment inside the declaration (items 4, 5).

Files beyond the line's touches: NarrowLocalScope.hx, PreferLocalFunction.hx (one doc sentence), JoinDeclarationAssignmentCheckTest.hx (two tests of the old refusal removed), NarrowLocalScopeCheckTest.hx, the arms json (+14), lint-fix/kit.json (+1 row), docs/lint-rules.md (regenerated).

arms: 9 run, 9 killed; 18 killed at the last gate. mutation-auto: 0 survivors in this slice's members; the 65 listed are in dev.Battery.impactSuite, dev.CloudResult.collectProbes and dev.SliceGate.suiteOutcome, untouched here. No mutant accepted.

Counted, not built: a first mention in a later if/switch: 6 bare declarations in src + tools/src, 0 would move. Assignment in every branch was not checked; no sibling library here.
Not run: corpus (left to the land), infra4, scrub, frozen.

reuse: matchesOf/collectMatches/matchPair: may a bare declaration move down its statement list to its first assignment -> owner JoinDeclarationAssignment, extended in place
firstAssignment: new: the first later plain assignment of a name in one statement list; it only loops over the owner NodeShape.assignmentOf
leftLineOf: new: composition of existing owners - CondRegionScan.opaqueCondRegions (the subtree walk, since this fix round), OccurrenceScan.referencedUnqualifiedInRange, NarrowLocalScope.deletableLine, ElementSpan.blankExtendedSpan
bare declaration and the line it owns -> NarrowLocalScope.bareSingleDeclaration / deletableLine, called (now public)
comment in the rebuilt region -> CheckScan.regionHoldsComment, called in place of the private droppedComment
Scan (typedef): new: bundles source, lexical regions and seams of one file for the private walk
