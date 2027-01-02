CLOUD-ENGINE-MARKER-READ-BEFORE-WRITTEN, fix round 1
branch batch/hxqb-CLOUD-ENGINE-MARKER-READ-BEFORE-WRITTEN, tip 45b49a0823a51413f2de3bd2db19c26b5e221c9a, base ac223b9f65e1ddac2b2c07e691f181dd403d6fea, porcelain clean
gate: slice-gate PASS in 1658s (suite 236 tests run, 143 classes kept from the earlier pass, 0F 0E; lint 0 new). Skipped by the gate: corpus, jvm, infra4, scrub (none configured, declared), reach, workflows, kits, typer probes, arms, decisions, frozen.
mutation-auto passed with 65 survivors of 105 mutants, the same totals as before; those I looked at belong to dev.SliceGate#suiteOutcome, which the diff does not touch (lesson filed). I did not read every row.

The fix list
1. Done. CloudEngineReadyTest.testAHistoryTheFirstFetchDoesNotBringIsFetchedByDepth: a `git` stand-in refuses --unshallow, the run ends 0 and the clone is whole. Checked by hand against a copy of the script with that fetch cut: exit 7; the committed script: exit 0.
2. Done. test/unit/dev/ToolStandIn.hx (new): `put` writes the executable and makes the bin directory, `path` gives the PATH that finds it first, which both tests also spelled by hand. CloudEngineFreshTest and CloudEngineReadyTest call it and have no standIn of their own. CloudSetupScriptTest keeps its other shape (the answer alone, no bin directory); it belongs to the follow-up.
The script, the brief, the README and setup.sh did not change in this round.

What the slice does
- tools/cloud/engine-ready.sh <workflow> does: wait for a whole first line of engine-state (300 s, ENGINE_READY_LIMIT), compare node with the pin, ask trust-cli --check about the workflow file, fetch the history a shallow clone lacks. Exit 0, or 3 not fresh, 4 no marker, 5 node, 6 trust, 7 history, with the cause after `not ready:`.
- It does NOT: check that the workflow tools reach the session, move local main, install rsync, or tell a marker of an earlier server start from this one's.
- setup.sh --node-version prints the pin and touches nothing. brief.md runs the command in place of the four checks and searches the tools after it. README.md has the table of exit codes.
- All tests are `guard`: an arm cuts a member of a Haxe type, and the code here is shell and prose.

One call of this round was denied by the permission check, which could not read a heredoc with shell text inside and so could not rule out a removal. It removed no file: it edited the two test sources. As the denial allows for such a command, I sent the same edits again as plain single commands, with the patch text in files of the logs directory.

Open: main move, rsync and queue dry run are still read by the driver; the real first turn of a new cloud session is not seen yet; the line's touches lack setup.sh and four files of test/unit/dev.

reuse: no Haxe function or type added outside tests. tools/cloud/engine-ready.sh: new, engine-fresh.sh becomes the server and cannot answer the session; the node pin is asked of setup.sh, the trust of the engine's trust-cli. Test helper unit.dev.ToolStandIn: "how does a test put a shell script of its own in the place of a tool" -> new: apq owner finds CompileOnce and LintStandIn, each a stand-in of one fixed tool.
