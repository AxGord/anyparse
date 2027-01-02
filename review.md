session 0af0d342
VERDICT: FIXES (round 1, tip db2a7f887a8a04dae7065ab6b9d1fa51c25990b4)

One behaviour defect in the new rule: --fix silently changes what a js program prints. The rest of the slice holds.

Fixes:
1. src/anyparse/check/scan/BinderReads.hx, FnMember:wildcardBoundOutside (with FnMember:hazardMentions): a `_` spelled in target code (a `NativeCodeScan` carrier: `js.Syntax.code('_')`, `untyped __js__('_')`) is not seen, so the rename captures it and --fix changes what the program does. Shown on js (review-probe/n/N.hx): `call((void, _) -> js.Syntax.code('_'))` with f(1, 2) prints 2 before and 1 after --fix; the same with `untyped __js__('_')`; `curry(_ -> void -> js.Syntax.code('_'))` and `_ -> function(void) return js.Syntax.code('_')` print 1 before and 2 after. `unread` already refuses a carrier that spells the binder's own name; the wildcard question must refuse it too. Smallest form: give hazardMentions the kinds as a parameter, so `unread` passes _hazardKinds and wildcardBoundOutside adds `|| hazardMentions(body, WILDCARD, [])` (carriers only; a nested `_ -> 1` must still let the outer one be renamed). Say it in the type doc section 'The wildcard is a binder too'.
2. test/unit/check/common/unused/UnusedCallbackParameterTest.hx: add a control pin with its @:killer arm in test/testkit/arms/anyparse.check.scan.json (type BinderReads, method wildcardBoundOutside, the new term cut): 0 findings for `h((void, _) -> js.Syntax.code('_'));`, `h((_, void) -> js.Syntax.code('_'));`, `h((void, _) -> untyped __js__('_'));`, `h(_ -> void -> js.Syntax.code('_'));`; 1 finding for `h(void -> js.Syntax.code('x'));`. In test/unit/check/common/loops/UnusedLoopBinderCheckTest.hx, FnMember:testAWildcardTheTokensDoNotShowRefuses, add `for (_ in xs) for (i in xs) js.Syntax.code('_');` with 0 findings, since the shared component changes that rule too.
3. [docs] docs/guide/lint/unused.md, section `unused-callback-parameter`: the sentence 'The parameter also keeps its name when the body reads another `_`' must say that a `_` in an interpolation, in an unparsed #if region and in a target code string counts as such a read.
4. [report] report.md: the `Does NOT` list must name the target code case of item 1, and ALSO CHANGED must say that unused-loop-binder now refuses there too. Drop the claim of handoff.md, least sure 1, that the rename is harmless because js prints 1 before and after: it tried only the order `(_, void)`, and the order `(void, _)` prints 2 before and 1 after.

Axes:
1. Correctness: item 1. Otherwise confirmed. The `every` count holds at the tip: 249 findings over src, test and tools, of which 18 are tools/typer-facts fixtures, so 231 without them (30 in src and tools, 201 in test); the top names match. All 249 fixes applied to a copy of the tree: `haxe test-js.hxml --no-output` passes, and a second lint reports 0. By default the rule reports 0 on src (the worker's 0 for the whole tree was not run again in full by me). `$v{_}`, `$e{_}`, `$a{_}`, `$i{_}` splices, `untyped g(_)` and `Syntax.code('{0}', _)` refuse; `macro trace(_)` is renamed, and a quoted `_` is no read, so handoff item 2 is right. `f.bind(_, 1)` in the body refuses the rename: a finding missed, never a wrong fix.
2. Reuse: BinderReads replaces the private functions of UnusedLoopBinder and both rules call it; no second copy is left. `apq owner` names it first for the read question.
3. Tests: the UCBP, BINDER-READS and re-aimed ULB arms, QUOTED and SHADOWING are KILLED in arms.log. The 6 accepted mutants were read against their members and their reasons hold. Missing: the pin of item 2.
4. Waivers: no `allowed:` row.
5. Prose: comments carry no measurement; no decisions line.
6. Design: judged every member of BinderReads and UnusedCallbackParameter, the changed members of UnusedLoopBinder (seamsOf, fileCtxOf, loopCandidates, keyValueCandidates, valueCandidate, keyCandidate, renamed) and the new tests. No shape of principles item 10 found.
7. Report: item 4.

Readings: probe kits with --compile: lint-fix 0 of 170 deviate, cli 0 of 532 deviate. The two rows the worker recorded without comparison (lint-fix #54, cli #493) were run on the base engine and on the tip: only the rule count in the census line differs, and the written files are the same. `dev parity` was not run: the slice touches no file of src/anyparse/query/cli. Lint speed was not compared with the base. Targets other than js were not run.

pre-existing:
- unused-loop-binder on the base has the same blind spot: `for (_ in [1]) for (i in [2]) trace(js.Syntax.code('_'))` is reported by the base engine too, and after the fix the js prints 2 where it printed 1. Item 1 closes it, since both rules ask the shared component, so no line of its own is needed once the fix lands.

follow-up:
- SHARED-LAZY-MEMO: UnusedCallbackParameter.unreadIn (readsOnce), UnusedLoopBinder.memo and ElementSpan.lazyRegions each write compute-once-and-keep by hand; one shared helper would replace them, and four accepted mutants with it. It needs an owner chosen for the whole tree, so it is not an item here.

review-probe row: probe-additions.json holds UCBP-NATIVE-WILDCARD, wrong on this tip.

<!-- verdict FIXES -->
<!-- reviewed-tip db2a7f887a8a04dae7065ab6b9d1fa51c25990b4 -->
