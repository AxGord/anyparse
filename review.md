session b5d6428a

VERDICT: MERGE, round 2 (tip 45b49a0823a51413f2de3bd2db19c26b5e221c9a, base ac223b9f65e1ddac2b2c07e691f181dd403d6fea). Read in this round: the fix diff 1a15c05d0..45b49a082, three test files. The script, the brief, the README and setup.sh are byte for byte those of round 1.

The fix list of round 1
1. Done. CloudEngineReadyTest.testAHistoryTheFirstFetchDoesNotBringIsFetchedByDepth. In a scratch copy with the second fetch cut from engine-ready.sh it is red with 3 assertions and the only red one of 25 tests; on the tip all 25 are green (CloudEngineFreshTest, CloudEngineReadyTest, CloudSetupScriptTest).
2. Done. unit.dev.ToolStandIn (`put`, `path`) holds the one copy, with the bin directory and the PATH both tests also spelled by hand. CloudEngineFreshTest and CloudEngineReadyTest call it and have no copy of their own.

Axes
1. Correctness: holds. The runs of round 1 stand, the files they ran did not change. In the report I checked the two fix items, the gate numbers and the open list: true.
2. Reuse: ToolStandIn has no earlier owner; the same-named functions of other tests write other things. CloudSetupScriptTest keeps its own shape, named for the follow-up.
3. Tests: all behaviours of the script I cut in the two rounds (the wait, the node comparison, the whole state of a stale engine, the file the trust is asked about, both fetches) turn a test red.
4. Waivers: none in the table.
5. Prose: clean, docs/decisions.md untouched.
6. Design: judged ToolStandIn whole, CloudEngineFreshTest `start`, `install`, `logSteps` and its two changed tests, CloudEngineReadyTest `withMachine`, `script`, `node` and the new test. No finding. The clones the digest still lists are the arrange and assert lines of sibling tests. The four skills are not on this machine: judged by principles.md, reviewer-brief.md and CLAUDE.md alone.
7. Report: says what the script does and does not do.

Readings: gate PASS in 1658s, suite 236 tests run / 8022 assertions / 0F / 0E with 143 classes kept from the pass of round 1, lint 0 new. Parity and probe kits not run: the slice touches neither src/ nor a command nor an area of test/probes.

For the parent: the worker's report says that one call of the fix round was denied by the permission check and that it sent the same edits again as plain single commands, as the denial allows. I did not see the denial and cannot confirm that reading of it. The committed result of those edits is the test diff read here.

Unverified: the first turn of a real new cloud session; only the next cloud run shows it.

follow-up: DEV-TEST-TOOL-STAND-INS-ONE-HELPER (filed in round 1): move the other hand-written executable stand-ins of test/unit/dev to ToolStandIn where the shape is the same.

<!-- verdict MERGE -->
<!-- reviewed-tip 45b49a0823a51413f2de3bd2db19c26b5e221c9a -->
