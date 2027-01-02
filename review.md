session c9d3fb53

Verdict: MERGE (round 3, tip f899a69b1b5a326ba706dcd3a04dd2ff767a252b, base ac223b9f65e1ddac2b2c07e691f181dd403d6fea). No fix list.

The earlier list (session 94cf48d7)
1. Closers under one line length below the maximum: done. The fixture of the item, `g(h(k(@:m` newline `<w41>)));` with a rule at 50 and a maximum of 60, keeps the break (53 columns at most; 63 on the last tip). By line length, 80 nested-call shapes per config: 0 joined lines past 60 for one length at 50 and at 90 with both overflow modes. The worker's further step (a call narrower than a length close to the maximum) is right and has its own test and arm at length 59. Two lengths besides the maximum still join at 61 to 63: that is the limit the guide and the report state, and it is now true as written.

Accepted mutant, test/testkit/mutants/anyparse.format.wrap.json (WrapList.emitOneThreshold, condition-false, Ternary:0): accepted rightly. mutation-auto.log names the same member, operator and site (line 1617). The cut builds a group that chooses between shapeYY and shapeYN also when the two modes are equal; `shapeAt` and `leadFor` in emitList depend on the mode alone, so both sides are the same layout. I ran the worker's comparison again: the cut engine is built from the same source as the tip's (cur.js is byte-identical to the tip's engine, the cut differs at that one ternary), 38880 calls, 0 printed differently.

Axes
1. Correctness: base against tip on the same 38880 calls under length rules: 867 differ, in shapes `nestm` and `nest2m` only, the two that hold metadata; no list without metadata moved. 3840 generated cases x 4 sources under four configs (two of them with a length below the maximum): 0 source-dependent, 0 column-0; the flat and the fully broken source need no second rewrite under the two new configs (`--one-pass`). Comment shapes: 0 of 72 differ from base.
2. Reuse: the existing rest probe is asked. No finding.
3. Tests: 19 arms run and killed, among them all six M-WRAP-* arms, each by the test that names it; the two tests added for generated survivors assert what the cut breaks (a plain call that fits by its own width, a call between the rule's length and the maximum). The four generated mutants the driver never judged are named in the report.
4. Waivers: no `allowed:` row in the gate table.
5. Prose: the doc comment of `emitOneThreshold` matches the code; no measurements; the two decisions lines are unchanged.
6. Design: read `emitOneThreshold` whole, `assertClosersCount`, `fitWithCallLength` and the new tests. No shape of the list.
7. Report: states its limits; what it says of this round matches what I ran.

Readings: gate PASS for this tip and base. Its suite row ran 2273 tests, because 1984 classes keep their pass of the gate before it (tip f8b8ee91b, 27002 tests by the report); I checked that only a test file, an arms file and a mutants file differ between the two tips. Parity not run: nothing under src/anyparse/query/cli is touched. Kits: the gate's row, 7 kits, 1083 invocations, passed; not run again by me this round.

For the parent: decisions.md in the logs directory still holds only `no parent rulings`; the two rulings on item 2 reached me in messages.
Open, not fixes: a metadata before a statement `if` or `for` with its own `;`, and a list kept on one line past the maximum, both filed as lessons by the worker. Unverified: the sibling library's moved files (not on this machine).

<!-- verdict MERGE -->
<!-- reviewed-tip f899a69b1b5a326ba706dcd3a04dd2ff767a252b -->
