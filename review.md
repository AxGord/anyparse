session ba54effc
VERDICT: MERGE (PREFER-KEYVALUE-LOOP-NEIGHBOUR-READ, tip 474ac8ec7, base ac223b9f6). No fix items.

For the owner's look: the line's exact repro (a collection named `short`) still gets 0 edits, on base and tip alike, with the reason `no singular of `short` names the element`. The rule's guide (docs/guide/lint/loops.md) promises report-only with a reason there, so check and doc agree. What the slice fixes is the second cause, found at recon: the same loop over a parameter with a plural name was withheld because `i + 1` counted as a possible toString call.

1. Correctness: holds. The line's hypothesis (the neighbour read blocks the fix) is false, and the report says so. Probes, base -> tip, lint --fix --dry-run --no-oracle:
- flags[i + 1], flags[(i + 1) % n] and '${i}': declined -> fixed (2 edits each, over the passes of one run). flags[i - 1]: fixed on both.
- `short`, '$i' and `n += src[i]`: declined on both, as the report says.
- The fixed form `for (i => flag in flags) if (flag && flags[i + 1]) return i;` compiles and runs under haxe --interp.
- Soundness: 24 forms where the name is not provably the range index (case captures, var capture, array and object patterns, inferred and annotated locals, multi-var, local function, lambda and function parameters, catch variables, element, key and value binders, a parenthesised or conditional range) stay declined on the tip; the positive control moves from declined to fixed.
- Whole repo, src + test, dry-run with both engines: prefer-keyvalue-loop 9 edits in 4 files and 153 declined on both (only the witness named in some decline reasons differs). The report's least-sure item 1 is now measured for seven other rules over MemberReach (prefer-value-loop, unused-loop-binder, redundant-map-iter-key, prefer-read-only-array, field-init-at-declaration, redundant-map-exists, scratch-field): output byte-identical, 6 edits, 108 declined.
2. Reuse: LoopBinders.bindingAt and TypeResolver.identBindingFrom are called, not copied. The type of a range index has two other answers with stricter proofs over contexts ImplicitSites does not hold: ComposedValues.intervalElement (the deep walk, named in the report) and OperandLoops.intervalTier (not named). The new one proves it by the absence of an overload of the interval operator. Accepted; see follow-up.
3. Tests: three control pins with arms KILLED in arms.log (M-SITES-RANGE-INDEX-UNTYPED, -ANY-ITERABLE, -OVERLOADED); the repro test is red on the base; auto-mutants of typeOf and rangeIndexType: 14, 11 killed, 3 not compiled, 0 survived. The 65 survivors in the row belong to dev.Battery, dev.CloudResult and dev.SliceGate, which the diff does not touch. No test of the slice holds that a nearer binder shadowing the index stays untyped; verified here by running, rows in probe-additions.json.
4. Waivers: none. Skipped rows: infra4, scrub, workflows, frozen, each with its reason.
5. Prose: no measurements in comments; the decisions line ends with the slice id.
6. Design: judged whole: ImplicitSites.typeOf, ImplicitSites.rangeIndexType, ImplicitSitesTest.conversions and its four tests, PreferKeyValueLoopNeighbourReadTest (fixedText and two tests), PreferKeyValueLoopCheckTest.testNeighbourReadFollowsTheBinderName. None of the listed shapes. Smell, not an item: fixedText repeats the canonicalize step of its siblings (two report-only clone infos).
7. Report: carries does / does NOT with reasons; its claims hold.

Readings: gate PASS in 7551s, suite 27244 tests 0F 0E, lint 0 new, kits row 7 kits / 1083 invocations passed. I did not re-run the kits or parity: the slice touches no kit area and no cli code.
Not verified: a run with the compiler oracle. Command: node bin/apq.js lint src --rule prefer-keyvalue-loop --fix --dry-run --verbose.
The skills preferences and preferences-haxe are not installed on this machine; the design axis was judged by the principles, CLAUDE.md, lang-haxe and architecture.

follow-up: RANGE-INDEX-TYPE-THREE-ANSWERS: three functions answer the type of a range loop's index, each with its own proof; give them one owner.

<!-- verdict MERGE -->
<!-- reviewed-tip 474ac8ec7a21387e83b20cf8734dd501f575d6b3 -->
