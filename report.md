BLOCKED at 9ab459e2a
MACHINE LIMIT, not a slice defect: the gate's `suite` + `corpus` branch was cut in both gates; every other row that ran is green on 9ab459e2a (build, arms, mutation-auto, lint, fmt, lists, kits, reach, jvm, typer probes).
The slice's own whole suite ran and PASSED in both gates: `suite-shard: PASS - 1963 classes / 26380 tests / 490755 assertions over 1 shards`, 2528 s (slice-gate/suite.log).
It then waits for the `base` branch, the whole suite of the untouched base commit (run because apq.json changed: slice-gate/suite-scope.txt). That one was cut both times: `made no progress for 2400 s - last started: base` (rows/base.json.log). BranchWatch.LIMITS gives base 40 min; a whole suite takes 42 to 48 min here on its 1 thread, plus 2 min of build.
A cut base leaves no reading and does not lift suite-base.pending, so `suite` waits until its own limit: `made no progress for 3600 s - last started: suite`. `corpus` never started, so it has NO verdict.
A third gate would very likely end the same way: a cut base run caches nothing.
What would settle it (the parent's decision, I changed nothing): the gate on the owner's machine, or here with a longer limit (BranchWatch reads SLICE_GATE_IDLE_MS) or 2+ threads for base and suite.
Done: rule, fix, tests, arms, docs, apq.json, 83 entries removed, committed as one commit. Left in the slice: nothing known.
