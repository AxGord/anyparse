BLOCKED at d2aeaadd7
ALREADY DONE on the base: the line's premise ("makes the logs directory unwritable with chmod 555 ... red as root whenever WF_PLUGIN_ROOT is set") does not hold on d2aeaadd7.
Commit 8e63e7f40 (slice CLOUD-TESTS-ANY-USER-ANY-GIT, 2026-12-27, an ancestor of the base) replaced the chmod 555 directory of testAFileTheRouteCannotCreateStopsTheStageAndARetryCreatesIt with a stand-in mktemp on PATH that refuses every user, root included; there is no skip for root.
Checked as root (uid 0) in the slice worktree on the base, with main's bin/test.js: WF_PLUGIN_ROOT=/opt/wf-market/workflow APQ_TEST=unit.dev.ReviewDecisionsStubTest node bin/test.js: 4 tests, 18 assertions, 0 failures, exit 0 (output: /home/user/.wt/anyparse/REVIEW-STUB-TEST-RED-AS-ROOT-logs/repro-root.txt).
Done: nothing changed, no commit, tree clean. Left: close the queue line as done by 8e63e7f40.
