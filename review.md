session d1fc6194

VERDICT: MERGE (no fix items). Tip d55f80f92, base c0b494aa0.

1. Correctness: holds. Compared with the real Haxe 4.3.7 compiler: 244 conditions (20 literals: numbers, quoted strings, version(...); 6 operators, define on either side; plus 4 mixed ones), each compiled under -D v=<value> for 7 values (4.300, 4.307, 5.000, 10.000, 4.3.0, 4.3.7, 10.0.0) and compared with the tags of `apq cond v=<value>`: 0 disagreements; every condition the compiler rejects is [maybe] and every condition it accepts is decided. Bounds: --and-up from 4.300 decides 84 conditions and from 4.3.0 decides 18; each answer equals the compiler's for every sampled value at or above the bound, 0 disagreements. This is sampling with a stand-in define `v`, since the compiler sets haxe_ver itself; `haxe -v` confirms haxe_ver=4.307 for 4.3.7. The line's premise that a quoted '4.0.0' compares as a version is false, as the worker says: it compares by characters. An unquoted 4.3.4 is a compiler syntax error, as the docs say.
   End to end (scratch file): split `enum`/`extern` headers fold to one line, the expression-position #elseif chain folds, regions left are reported with their reason and counted apart (1 by another flag, 2 by haxe_ver itself); the malformed arguments tried (`haxe_ver>=4.3`, `=latest`, a value with --undefined, --and-up without a value) exit 2.
   parity: 2 of 146 invocations differ, `cond --help` and `resolve-define --help`, both intended. Kit test/probes/cli: 0 of 532 invocations deviate.
2. Reuse: CondValues stays the one comparator; DefineHypothesis and HxDefineValues answer questions `apq owner` shows no other component for. No copy found.
3. Tests: arms row 85 killed, 0 survived (gate reading). The forms the line asks to pin are pinned: split header, expression position, #elseif chain, nested region, brace-less body refused. --and-up is pinned on literal argv for both commands. mutation-auto: 0 survivors in this slice's members; the 65 in the totals are in dev.* members outside the diff, cause not traced. The HaxeRefShape.shape mutant (the defineValue line deleted) counts as killed because it hung; by reading, DefineHypothesisTest.testAValueIsSpelledByTheGrammar would fail on it. I did not run it.
4. Waivers: none in the gate table. No mutant acceptance is left in the diff.
5. Prose: one decisions line, in form. Nit, not a fix item: one line of docs/guide/editing.md was not rewrapped.
6. Design: judged DefineHypothesis (new, facts, describe, read), HxDefineValues (read, spell), CondValues (truth, compare, decided, holds, order), CondRegionLiveness (leavesOpen, flagValue, openTest, names), CondResolve (resolve, undecidedBy), CondQuery.regionsMentioning/buildRegion, ReachLiveness.deadOf, CliArgs.statedDefine, CondCommand and ResolveDefineCommand changes, and the new tests. No listed shape found in them. Splitting NAME=VALUE at the first `=` is reading one command argument through a shared helper, not source text. The skill preferences-haxe is not installed here, so that part was judged from preferences, CLAUDE.md and the principles only.
7. Report: carries its does / does NOT part, and its limits match the code.

Not verified: the sibling library measurement (left to the parent by the line); the suite, arms and corpus numbers are the gate's readings.

pre-existing (design, untouched code): CondValues.version / parts read a semantic version by indexOf, substr and split (principles item 9).

<!-- verdict MERGE -->
<!-- reviewed-tip d55f80f92e1dd6166f4855f86e0280cb012dc486 -->
