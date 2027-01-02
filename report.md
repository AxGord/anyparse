RESOLVE-DEFINE-BY-VERSION, cloud fix round
branch batch/hxqb-RESOLVE-DEFINE-BY-VERSION, tip d55f80f92e1dd6166f4855f86e0280cb012dc486, base c0b494aa0, porcelain empty
gate: slice-gate: PASS in 4862s. arms 85/85 killed; suite 27555 tests, 0F 0E; corpus 671 pass; lint 0 new; fmt 0 moved (no sibling library here); infra4, scrub, workflows, frozen skipped.

Fix list
1. Red arm: testAnExactValueDecidesEachComparison reads its hypothesis from the text `haxe_ver=4.3.7` inside the body, so M-HAXE-VER-RELEASE is killed again. The static stays for the one other test that uses it, built by the constructor.
2. Accepted mutants, read again: all 3 (ResolveDefineCommand.resolveFiles, the pre-filter) were NOT equivalent. Without the pre-filter a walk looks up the formatter config of a file that does not name the define and prints its ignored settings on stderr, so the recorded reason `nothing is printed` was false. The 3 records are withdrawn; testAWalkSaysNothingOfTheConfigOfAFileWithoutTheDefine pins the behaviour with the new arm M-RESOLVE-DEFINE-PREFILTER, and the comment that said `for speed alone` is corrected. The mutants file equals main's again.
   mutation-auto: 0 survivors, 0 errors, 0 unchecked in this slice's members. Its totals line says 65 survived: all are in dev.Battery.impactSuite (21), dev.CloudResult.collectProbes (11) and dev.SliceGate.suiteOutcome (33), files this slice does not touch. One mutant of HaxeRefShape.shape counts as killed because it HUNG before its first test, not by an assertion.
3. Main is taken in (c0b494aa0) and the whole gate ran; suite, corpus and mutation-auto all have a reading on this tip.
4. The sibling library measurement was not done, as ordered.

What ships: `<DEFINE>=<value>` and `--and-up` for apq resolve-define and apq cond. Does: decide a comparison under an exact value as the compiler does, and under a bound only when every value from it up agrees; fold; report each region left with its reason and count the two reasons apart. Does NOT: decide a quoted literal under a bound (strings compare by characters), simplify a mixed condition, or accept `haxe_ver>=4.3` (the shell would redirect).

Reuse: CondValues stays the one comparator; DefineHypothesis and HxDefineValues are new owners.
Mechanism: right, the evaluator lacked only a value for the define.
Open: the library measurement (parent). No reviewer has read any of this patch yet: the review must cover all of it, not this round.
