BLOCKED at 4f8546b71
GATE MACHINE LIMIT, not the slice: the corpus row never reports (`its branch left no report: wf-run timed out after 7200000 ms`), twice in a row.
DONE: the one review item. Test IntroduceParameterObjectSliceTest.testACallLeavingAnArgumentOutRefuses (pin control), arm M-INTROPARAM-OMITTED-ARGUMENT-FOLDED on callSiteEdits, KILLED at a1757024e. No src change in this round. Commit 4f8546b71 on main 10936ab9e, tree clean.
LAST GATE: every row that ran is green (suite 27227 tests 0F 0E, mutation-auto, fmt, lint 0 new, kits, typer probes, reach; arms skipped as killed before and untouched); only corpus did not run to its end.
WHY: suite and corpus share one branch under one command cut at 7200s. pool.log: `released failed: pid 18415 held 2 threads for 7200s`. The suite took 3691s of it, the corpus had run ~3500s and its progress file moved one second before the cut. The gate before: suite 3826s, same end.
CORPUS READINGS OF THIS SLICE: passed in two earlier gates, 671 pass / 231 fail of 946 both times, at f8d5ebd34 and at a1757024e (this round's test already in); the branch then took 4427s and 6454s. Main has moved since, so they are not a reading of this tip.
ALSO: the first red of this round was mutation-auto, cut as silent after 7200s in the pool queue for its build lease; it passed in both later gates.
NOT SHOWN: the same cut on the base commit, since a gate is never typed by hand.
LEFT: a corpus reading at this tip. It needs a longer limit for that branch, corpus in a branch of its own, a faster machine, or the gate on the owner's machine. A further gate here may pass or be cut again, it is at the limit. Nothing was waived, no --allow used.
