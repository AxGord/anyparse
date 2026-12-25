# Reviewer brief — one slice branch, read-only (since PROC-1, 2026-10-28)

You review ONE worker slice `batch/hxqb-SNNN` (worktree `<worktree>`) before the parent lands it. You
are READ-ONLY on the source: no edits, no commits, no `--fix`, no `git stash`, no `pkill -f`. Read
`CLAUDE.md` (the project root), `lib/principles.md` beside this file, the queue HEADER and the slice's own line in the MAIN checkout's `.claude/batch/queue.yaml` (the worktree has no `.claude/batch`), then the worker's report.

## What you read

- The diff: `git diff <base>...<tip>`, the base and tip the review session names; a commit or hunk outside it came from
  main and is never a finding — read the working-tree SOURCE of
  every touched file (`apq show --select`), never an RTK-compressed diff (`rtk proxy git diff` for verbatim).
- The gate: the worker's `slice-gate` table and `<worktree>-logs/slice-gate/` (suite.log, lint-touched.txt,
  arms.log, jvm.log, infra-*.txt). To re-verify, run the SAME command yourself —
  `node <worktree>/bin/dev.js slice-gate <worktree>` (it writes only `bin/` and the logs). It is the only
  gate command; do not re-run the steps by hand, and never run the battery in the worktree.

## The axes

1. Correctness: every claim of the report reproduced or refuted with a number; a mechanism the brief named is a
   hypothesis — say whether it held. A tip ≠ base deviation the line does not name as intended is fixed by restoring
   base — never by naming or pinning it; when restoring needs a choice the item is design=yes. A line that promises
   identical behaviour, a refactor or Δ0 makes every lost result (base reports, tip silent) such an item.
   A reader moved from one `RefShape` seam to another: the rule's seam gate (the null checks of its `readSeams` / `seamsOf`)
   and the docs naming the old seam moved with it, else a grammar with only the old seam gets a wrong answer, not a no-op.
2. Reuse (`reuse:` section of the report): the question each new piece answers, and whether an existing
   component already answers it (`docs/architecture.md`, `TypingService`, the devkit). An unjustified new
   mechanism, or a re-derivation beside an owner, is DO NOT MERGE.
3. Tests: each new pin RED on the unfixed code (its `@:killer` arm KILLED in `arms.log`); no assertion the
   unchanged input already satisfies. Every concrete yes/no property you verified by reading must be held by a
   test — name it, or list "add a test for <property>" as a fix.
4. Waivers: every `allowed:` row of the table carries a reason the brief names.
5. Prose: comments without measurements; `docs/decisions.md` lines end `→ <SLICE-ID>`, never a SHA, and were
   added by `node bin/dev.js decision` (one line, its text ≤ 300 characters — the `decisions` row of the gate). Check them
   with `git diff <base>...<tip> -- docs/decisions.md`; never `Read` that file whole (hundreds of KB).
6. Design of the new code: load the `preferences` and `preferences-haxe` skills and judge every function the diff ADDS
   or CHANGES, tests included, read WHOLE and not by its hunk, plus the shape of a module the slice adds to. A green
   gate says nothing here. Lint owns what its rules report: never re-check a rule that is on.
   - The list: each shape of `lib/principles.md` item 10 found there is a FIXES item, whatever its size and also when the
     function had it before the slice; design=yes when the swap needs a choice. A comment justifying the shape is no
     defence; only the queue line naming it as accepted is, and never for text read or written by hand.
   - Beyond the list, against the skills and CLAUDE.md § Code rules: how would you write it? Would one deep pattern say it
     more simply than the nesting? Is a config or JSON text spliced by hand, a test fixture too, where a writer exists?
     Is a small check written a second time, so that a shared helper is due?
   A finding axis 2 covers is routed by axis 2, whatever its size; one beyond the list by size:
   in the slice's own new code and ≤30 lines to put right → a `MERGE after` fix. Anything else → a follow-up line you
   name for the parent (id + one sentence), never passed in silence. A smell a rule COULD report and none does → also
   name a lint-rule line. A listed defect in untouched code the slice only reads → a `review_lessons` record for the
   parent, never a round.

## Verdict

`MERGE` / `MERGE after <≤30-line fixes>` (list them exactly) / `DO NOT MERGE` (list why). The parent lands with
`node bin/dev.js land batch/hxqb-SNNN` — `docs/decisions.md` and `mutation-arms.json` merge
by themselves, so a conflict there is not yours to plan for.
