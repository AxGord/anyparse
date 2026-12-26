BLOCKED at 0221d35be
The gate's suite row is red on ONE test that is red on the base commit too, on this machine only: unit.dev.SiblingApplyTest.testAFailedCopyLeavesNoBackupSoRunAndRestoreRefuseAndASecondPrepareWorks. Every other row that ran passed.
Cause: the test does `chmod 000` on a file and expects the copy to fail; this machine runs as uid 0, which reads the file anyway (`line: 495, expected 10 but it is 0`).
Base proof: the main checkout's bin/test.js at a9160afb4, APQ_TEST=unit.dev.SiblingApplyTest: failures 8, errors 0, all in that one test. Log: /home/user/.wt/anyparse/CASE-CAPTURE-NULL-CONSTRUCTOR-logs/base-sibling.log
Gate 1 had two red rows. suite: 17 tests of SiblingApplyTest, `could not launch rsync (spawn rsync ENOENT)`; I installed the rsync package on this machine with apt-get, 16 of them pass now. mutation-auto: 1 survivor (the qualifier check), killed since by the new test testAFieldOfAnotherTypeNamedLikeAConstructorStays.
Gate 2 (4197 s): suite FAILED as above; mutation-auto 8 mutants, 6 killed, 0 survived, 2 not run (`no copy of it in the composed build`). The 7 arms were killed at gate 1, the two new ones included, and skipped at gate 2 as untouched.
Skipped: corpus (no case in the impact suite), infra4 and scrub (none configured, declared), workflows, decisions, frozen. Waived: nothing.
Done: the slice is ONE commit, 0221d35be, on a9160afb4; tree clean. run 1's patch, its source unchanged, plus that one test. The line's touches does not list test/testkit/arms/anyparse.check.common.control.json, which the commit changes.
Left: a suite row from a non-root machine, or the parent's decision on that row; then review.
