session ff5251cf

VERDICT: FIXES (round 2, tip 249e600c5, base d2aeaadd7). All six items of round 1 are done. What is left is one sentence in the docs and the same one in the report; no code or test change is asked for. I missed this case in round 1.

Fix list:
1. [docs] docs/formats.md, the TsvQueryPlugin paragraph, its last two sentences ('one that would add or remove a row or a column is refused' and 'on the first one, where it would take the tab or the line end too, it is refused'): false for a last row of one cell with no line end. File 'a\nb' (no final line break): `apq remove-element l.tsv --select Row --nth 2` answers exit 0, 'removed Row', and leaves 'a\n'; `replace-node l.tsv --select Cell:b ''` leaves the same; `remove-element` on the only cell of the file 'a' leaves an empty document. Add the exception: a last row of one cell that no line end follows is no row once its cell is emptied, so an op that empties it removes that row. Text only, no change of behaviour.
2. [report] report.md, 'What it does', the edit-op line ('Adding or removing a row or a column is refused, EXCEPT ...'): name the same second exception.

Round 1 items, re-checked on this tip
1 Byte order mark: done. The worker's wider statement is right: a mark that opens the file and one that opens a later cell are both dropped by fmt --write, and replace-node refuses both files as not canonical; a mark inside a cell is kept. Held by testAByteOrderMarkIsNotWrittenBack.
2 remove-element: done, and the worker corrected me: the first column of a row is refused where the op would take the tab or the line end (Column:0 of 'a\tb' exit 1, Column:1 exit 0). Held by testRemoveElementEmptiesACell. The remaining case is item 1 above.
3 Doc.hx: both ctor docs name WriterCodegen.ruleCall.
4 spanOf: QueryNode.requireSpan owns the check; the three projection copies and the JsonLayoutWriter wrapper are gone. Held by QueryNodeTest and M-NODE-SPAN-MADE-UP, listed killed. MoveElements.spanOf is left alone; the handoff says it answers a made-up span where there is none, which I did not re-read.
5 JsonQueryPlugin.refShape starts from super.refShape().
6 Report: both exclusions are stated.

Readings
- parity: 1 of 146 invocations differ - base d2aeaadd7 engine, tip GRAMMAR-TSV/bin/apq.js; the one DIFF is the `get` line of the usage text, intended.
- kit cli (--compile): 0 of 531 invocations deviate, 0 known-defect row(s) moved. The other kits were not re-run by me this round; the gate's kits row passed, 7 kits, 1048 invocations.
- JSON replace-node and Mermaid ast and search answer on one scratch file each after the spanOf swap.

Axes
1 Correctness: item 1.
2 Reuse: the new piece is requireSpan, listed in the report; no copy left in the three projections.
3 Tests: the 35 arms listed as killed were killed at tree 64d22273e, which differs from this tip only by test/testkit/mutants/anyparse.grammar.json.json (checked with git diff), so they carry over. The suite row ran 1940 tests on this tip and vouches for the rest from the previous gate; I take that count from the report. mutation-auto: 50 of 56 killed, 0 survived, 1 accepted, 5 not run (all in CodelessGrammarPlugin.metavars, not covered by the row). New mutant record JsonLayoutWriter#spansLines@GtEq:0: read against both callers, writeContainer (layoutOf has checked the opening bracket) and writeNew (the model is a container of the same kind). The text opens with its bracket, so a line break is never at index 0 and the reason holds. By the report the gate counts that mutant killed only through MutantLedgerTest, which the worker disclosed and filed as a lesson. No test holds the case of item 1; I name it here and do not ask for one, since the behaviour is what the caller asked for.
4 Waivers: no `allowed:` row. Skipped: infra4, scrub, workflows, decisions, frozen.
5 Prose: no measurement in the new comments.
6 Design: judged QueryNode.requireSpan, TsvProjection.cellSpans and rowOf, JsonQueryPlugin.refShape, the call swaps in JsonLayoutWriter, JsonProjection, MermaidProjection, PackageDocumentCarry and TypePathRegistries, and the new tests. Nothing found. `preferences-haxe` was not on this machine in round 1; judged by `preferences`, principles.md item 10 and CLAUDE.md.
7 Report: item 2.

Open, no fix item: the mark dropped inside a document and the 'result does not parse:' prefix on a refusal are both in the worker's lessons.json.

<!-- verdict FIXES -->
<!-- reviewed-tip 249e600c5d89d71423285dbd98bb961112e075ed -->
