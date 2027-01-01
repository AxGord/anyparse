session 689d03b8
Verdict: MERGE (round 2, tip c372bbff8, base 10936ab9e)

The earlier fix list, checked against the fix diff
1. Done. FactsInlinedCalls.resultOf stops binding at the first optional parameter. My probe p2 rerun on the new tip (js): `Array<Array<Null<Int>>> = [for (e in xs) Inl.skip(e.length, nu)]` is now declined, so the wrong proof is gone; the rows that were right before (Inl.pair in p2, and p1) are still rewritten. Pin testAnArgumentFromAnOptionalParameterOnBindsNothing, arm M-FIC-OPTIONAL killed by it; M-FIC-REST, re-aimed, killed by its own test. The guide names the limit.
2. Done. Guard pin for `this.up(e)`, and the guide names it. My item was wrong on `super.up(e)`: the rule never reports it (p6: 7 findings on 8 rows), so it was not a declined fix. The worker's correction stands.
3. Done. The guide states that a build which compiles the callee plainly answers alone for a call the text does not tie to its callee. p5 rerun: as described.
4. Done. The report names these limits and withdraws the earlier claim.

Axes
1. Correctness: p1, p2, p5 and p6 rerun on js; no wrong proof but the pre-existing one below. The worker's neko and hl runs, and the two-build probe for `?.` and `this.`, were not repeated by me.
2. Reuse: the round adds no function outside tests.
3. Tests: 26 arms run, 26 killed, 39 not run (killed at the last gate, untouched since). The limit of item 3 has no pin, which the report says; it is base behaviour queued below, not a property to hold.
4. Waivers: no `allowed:` row.
5. Prose: nothing found.
6. Design: judged resultOf and the two new tests whole; nothing found.
7. Report: the exclusions are complete for what I probed.

pre-existing: a `using` call (an alias receiver goes the same way) whose callee is inline in one build and plain in another is proven by the plain build alone (p5 a2; the same on the base engine in round 1).
follow-up: FACTS-DUMP-TEST-BUILDER, one shared test helper that builds the facts dump from typed records, in place of the JSON text each facts test writes by hand.

Readings
Gate: slice-gate PASS in 7840s, 27527 tests, 0F / 0E, read from its table and not rerun. Kits: read from the gate row, 7 kits, 1083 invocations, passed; not rerun this round.
parity: not run; the slice touches nothing under src/anyparse/query/cli and no command.

<!-- verdict MERGE -->
<!-- reviewed-tip c372bbff877e6af1399e12b62bd54cdd8e564552 -->
