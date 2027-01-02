BLOCKED at d584538
BASE-RED suite row: unit.dev.LandHoldTest.testTheWaitIsARowOfItsOwnAheadOfTheSteps, line 80: the output does not contain 'waiting for the anyparse-land lock'.
Proof from the base: the same one test, built from a git archive of the plain base 97166c672, fails 25 of 25 runs at the same line (logs: /home/user/.wt/anyparse/UNREAD-CALLBACK-PARAMETER-NAMED-VOID-logs/flake/). tools/ and test/unit/dev are identical in the slice and the base. The test came with the base by this gate's sync (ac223b9 -> 97166c6, LAND-LOCK-IN-PROCESS).
Cause: the stand-in holder runs 'sleep 1', and LandLock.hold says it waits only after SAY_AFTER_MS = 1000 ms; here the process starts so fast that the grant comes before the message.
origin/main 61da1dd leaves the test, LandLock and LockRunner unchanged, so a sync does not cure it.
Done: review items 1, 2 and 3 in the slice commit d584538e4 (tree clean); item 4 in report.md and handoff.md. Every other gate row that ran passed.
Left: main's test fixed (a longer hold in the test, e.g. sleep 2), or the owner's decision on the row; then gate again and review.
