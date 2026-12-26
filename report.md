BLOCKED at a9160afb4
Environment, not the slice: the local ref `main` is stale. main = f05a32e26, origin/main = a9160afb4 = this branch's start (the line's own base:).
The workflow measures against `git merge-base HEAD main`, so 5 commits already on origin/main count as this slice's.
Proof, with no commit of the slice made: `git rev-list --count main..HEAD` = 5, `git rev-list --count origin/main..HEAD` = 0.
1) commit step: `refused: 5 commits on the base — the slice is ONE commit` (exit 2). No gate ran.
2) check's lint-new: 33 new findings, 32 of them avoid-reflection in files the slice does not touch; that rule was switched on by c363e6de9, one of the 5.
Needed from the parent: fast-forward the LOCAL ref (no push): `git -C /home/user/anyparse fetch . origin/main:main`, then run the line again. I did not move the shared ref myself.
DONE, uncommitted, kept as /home/user/.wt/anyparse/CASE-CAPTURE-NULL-CONSTRUCTOR-logs/slice.patch (`git apply` on a9160afb4): PreferCaseCapturePattern.comparesAsPattern asks CaseSlotTypes.admitsNull for an argument-less constructor; 2 arms, tests, guide text.
Verified: filtered suite (unit.check.common.control., unit.check.scan., unit.query.CaseSlot plus the guards) failures 0; before/after probe on --interp and js.
LEFT: commit, gate (its arms have never run), review.
