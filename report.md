PREFER-MAP-BODY-INLINE-CALL: fix round 1 done, ready for review.

Branch batch/hxqb-PREFER-MAP-BODY-INLINE-CALL, tip c372bbff877e6af1399e12b62bd54cdd8e564552, base 10936ab9e (main moved one commit, guard-return; the slice was synced onto it). Porcelain clean. Nothing pushed.
Gate: PASS in 7840 s, first run of this round. 27527 tests, 0F/0E; 26 arms run, 26 killed, 39 not run (killed at the last gate, untouched since); lint 0 new; corpus row passed; reach 0 unreached.

The fix list:
1. Done. FactsInlinedCalls.resultOf stops binding at the first optional parameter. Reviewer's probe p2 on js, neko and hl: the wrong row (Array<Null<Int>>) is now declined; the right one (Array<Int>) still is. Control pin testAnArgumentFromAnOptionalParameterOnBindsNothing, arm M-FIC-OPTIONAL. Limit named in loops.md. M-FIC-REST was re-aimed, since its text changed.
2. Done, with one correction. Guard row for this.up(e), and the guide names it. super.up(e) is not declined: prefer-map does not report it at all (p6: 7 findings on 8 rows, super the missing one), because a closure cannot call super, which the guide already said. The guide now says that beside this.
3. Done. The guide says that a build which compiles the callee plainly answers alone for a call the text does not tie to its callee. My two-build probe shows this for using, ?. and an alias of the callee's type. It does not hold for this.: the plain build types `this`, so the call is tied and declined. No test pins this limit.
4. Done below.

What it does: a body that calls a function the compiler expanded in place (inline, extern inline, Array.map) has the type the callee declares, its type parameters bound by the receiver and the arguments, so prefer-map rewrites it when that is exactly the element type.

What it does NOT do: it leaves the comprehension where
- a type parameter is unbound; an argument at or after an optional parameter binds nothing;
- the callee is overloaded, its result is Dynamic or unknown, or the value is converted;
- the body is this.method(e) (super.method(e) is never reported);
- the callee leaves no trace (returns its argument, a constant, or calls another inline method of its name);
- the text ties the call to its callee and two builds differ or one is unproven.
A call through using, ?. or an alias of the callee's type is declined only while no build compiles the callee plainly. With one that does, its type stands alone and a wrong rewrite is possible, as on the base; the earlier report denied this.

Mechanism: half right. The facts had no type for such a call, as the line says. But the type recorded for the expanded code is not the call's type, so it only confirms the declared one. Scratch project: base (js) 12 edits, 17 declined; tip on js, neko and hl 21 edits, 0 reverted, 8 declined, rerun this round with the same output.

mutation-auto: 65 survived, 1 accepted. All 65 are proof tracks of pins already on main (dev.SliceGate 33, dev.Battery 21, dev.CloudResult 11). The accepted one is FactsTypeOracle#sameHome@And:1, as before.
For the reviewer: apq.json gains one line (FactsInlinedCalls may read CompilerFacts). Two guard pins: the ?. call and this.up(e). Without haxe, PreferMapInlineBodyTest passes as skipped.

Files of this round: src/anyparse/query/FactsInlinedCalls.hx, test/testkit/arms/anyparse.query.json, test/unit/check/haxe/loops/PreferMapInlineBodyTest.hx, docs/guide/lint/loops.md. Reuse: this round adds no function or type outside tests; the slice's list is in the reuse key.

reuse: This fix round adds no function or type outside tests; it changes FactsInlinedCalls.resultOf in place.
FactsInlinedCalls.typesAt: what type has the value of a call the compiler expanded in place -> new: FactsAppends (the owner) is extended and calls it; before this slice nothing read expanded calls for a type
FactsInlinedCalls.writtenAt: what method, receiver and arguments does a call in the text name -> uses NodeShape.methodCall and TreePath.withSpan; new: CallbackScan and UnseenCode answer about callbacks and storage, not about the ranges of a written call
FactsTypeTree.match: bind the type parameters of a declared facts type against an applied one -> moved out of FactsInstances.unifyInstance, which now calls it
FactsTypeTree.substitute: put bound types back in place of type parameters -> new: FactKinds and TypeNameBinding, the top hits, do not work on FactsType trees
FactsTypeTree.eachParameter: moved out of FactsInstances.unresolveParameters
FactText.writtenName: the simple name source writes for a facts type id -> moved out of FactsTypeOracle.sameType, whose two callers now call it
FactKinds.IMPL_SUFFIX: moved out of FactsTypeOracle
FactsTypeOracle.treeOf: the parse homeOf did inline, now shared with appendedValue
