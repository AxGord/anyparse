FMT-EXPR-META-BREAK-COLLAPSES-WHEN-FITS, fix round 2

Branch: batch/hxqb-FMT-EXPR-META-BREAK-COLLAPSES-WHEN-FITS, tip f899a69b1b5a326ba706dcd3a04dd2ff767a252b on main ac223b9f6 (synced in this round), porcelain clean.
Gate: slice-gate PASS at the second gate. Arms 19 run, 19 killed (49 kept from the last gate); corpus 671 pass; fmt 0 moved; lint 0 new.
Read the suite row with care: it shows 2273 tests because only the 184 classes the last edit reaches ran again. The other classes keep their pass of the gate before it (tip f8b8ee91b, 27002 tests, 0 failures); between the two tips only a test file, an arms file and a mutants file differ.

The first gate of this round was red on mutation-auto: three generated mutants of emitOneThreshold survived.
- Two showed missing tests. Added: a call without metadata still fits by its own width (arm M-WRAP-PLAIN-LIST-COUNTS-REST), and a call between the length of its rule and the maximum is no overflow (arm M-WRAP-LOW-THRESHOLD-AS-OVERFLOW).
- The third is accepted as equivalent in test/testkit/mutants/anyparse.format.wrap.json: it builds a choice between two shapes of the same mode. I built it: 0 of 38880 generated calls print differently.

Review item 1: done, by the local change and one step more.
- With one line length below the maximum, WrapList.emitOneThreshold now counts everything after an annotated expression, all closing brackets and the semicolon.
- The suggested change alone left a gap when the length is within a few columns of the maximum (57-59 of 60): a call narrower than that length was never asked. That side asks the same fit now.
- Lists without metadata build the same layout as before.
- Tests testEveryCloserCountsPastALengthBelowTheMaximum (length 50) and testEveryCloserCountsShortOfALengthBelowTheMaximum (length 59), both sources, 60 columns and 61 to 64; each has its own arm.
The guide needed no change: its limit, two or more line lengths besides the maximum, is now true as written. The doc comment of emitOneThreshold is corrected.

Limits that stay
- Two or more line lengths besides the maximum: only the first closing bracket counts (a recursion past the parameter cap, not a local change).
- A list its own rule keeps on one line keeps the pair on it, past the maximum too. Call rules that never name the maximum are such a rule.
- mutation-auto counts as killed 4 mutants that no test judged (`the parallel process driver failed`), the same four as last round: breaksAfterHead return-false and return-true, emitZeroThreshold both operands. Hand arms cut two of them; for the other two the reviewer named the tests by reading. Its 65 survivors are in dev.Battery, dev.CloudResult and dev.SliceGate.

Unchanged from the earlier rounds: one layout per tree under `lineEnds.metadataOther: fit`; a comment in the gap or after the metadata's closing bracket, a block, a statement `if` or `for` with its own `;`, a local static and a `#if` region keep the source's break; a trailing line comment counts; CollapsePass leaves a HardFlatten region as it is.
Reuse: nothing new; the existing rest probe is asked.
Queue line: test/testkit/mutants/anyparse.format.wrap.json added to touches.
Open: the two-lengths limit; the sibling library was not read by the fmt row on this machine.
