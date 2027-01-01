CLOUD SLICE {{ID}}: take ONE queue line of this repository through its own workflow, `{{WORKFLOW}}`, up to a reviewed and fully gated commit, and return the result as a pushed branch. The commit is landed later on the owner's machine, never here.

You are the dispatcher and top session. You do not write the code yourself: the agents the workflow asks for do (recon, worker, reviewer), with the model and effort each prompt names.

Hard rules
- The ONLY push allowed is the result branch `cloud/{{ID}}-result`, once, by the command of step 5 or the push command it prints. Never push `main`, another branch or a tag, never force, never open a PR or an issue. Every agent you spawn gets this rule in its prompt.
- Never edit a workflow YAML, the engine (/opt/wf-market), hooks, settings or the trust record to get past a failure. Never fake a result or waive a red gate row on your own.
- Never run a gate, a battery, a land or the arms by hand: they are steps of the workflow.
- Wait by events only. An agent or a workflow command in the background wakes you when it ends: end your turn and wait. An agent's hand-back is its end: act on it at once, never wait for a second notice. No sleep loops, no polling. A gate may take hours on this machine: that is expected.

1. Preparation, in the repository's directory, which `git rev-parse --show-toplevel` prints and which is `<repo>` below (print each result and its wall time):
   - The workflow engine first, before anything is built: load the `mcp__plugin_workflow_wf__` tools (`ToolSearch` waits for a server that is still starting), then `cat /opt/wf-market/engine-state`. Its first word must be `fresh:`. When it is `STALE:` or `unknown:`, when there is no such file, or when the tools do not come, this session has not got the engine's master: go to step 5 at once. The first line of the file, which names the commits, goes into the reason of the stop (`--stopped`), the whole file into the account below the table.
   - `node -v` must be the `NODE_VERSION` of `tools/cloud/setup.sh`; `node /opt/wf-market/workflow/build/trust-cli.js --list` must name `<repo>`. If either is wrong, go to step 5 and report it.
   - Full history: `git rev-parse --is-shallow-repository` must print `false`; otherwise `git fetch --unshallow origin main || git fetch --depth=1000000 origin main`, then `git rev-list --count HEAD` must count thousands.
   - The machine image holds an OLD local `main`, and the workflow measures the slice against it. Move it: `git fetch origin main && git checkout -B main origin/main`. Then `git rev-parse HEAD main origin/main` must print one commit three times, and `git status --short` must be empty. From then on the workflow moves local `main` itself, before each sync of the slice (`dev main-pull`, a fast-forward, never a push): never move it by hand after this point. This clone is yours alone: a stale ref or leftover of this clone is yours to put right, here and later, without asking.
   - rsync: `command -v rsync || { apt-get update; apt-get install -y rsync; }`, then `rsync --version` must answer. Without it a test of the suite is red.
   - Build the tools once, before the next point and step 2, which need them: `haxe tools/dev.hxml`, `haxe bin/apq-js.hxml`, `haxe test-js.hxml`.
   - The queue: `node bin/dev.js cloud-take {{DIGEST}} --queue-cli /opt/wf-market/workflow/scripts/wf-queue`. It adds the task below, which it reads from this session's transcript, and prints `{{ID}} added, human_gate look`. Never add the line yourself and never retype it: a key lost on the way changes what the run does. When it finds no transcript, save this message's JSON block, its two fence lines included, to a file outside the repository and add `--brief <file>`; a changed block is refused. Any other refusal → step 5. Then `/opt/wf-market/workflow/scripts/wf-queue .claude/batch/queue.yaml --dry-run` must name the line as admitted.
```json
{{TASK}}
```

{{ROUND}}2. `mcp__plugin_workflow_wf__start({workflow: "{{WORKFLOW}}", cwd: "<repo>"})`. Drive this session YOURSELF, even when the answer hands you a DRIVER call: a driver agent has no Agent tool on this machine and cannot start the worker or the reviewer. Follow every prompt exactly, and spawn the agents it names with the model and effort it names. The claim step marks the queue: do not mark it first. After the claim read the line back: when its status is not `running`, `queue_mark` it so. Give the agents you start these notes:
   - The skills `apq` and `apq-write` do not exist on this machine. Read `docs/cli-query-tool.md` (search it, never read it whole) and `node bin/apq.js <command> --help`. Every read and edit of a .hx file goes through apq.
   - This machine has no Codex, no sibling project (a path in a home directory that the line names is not here) and no Windows VM. `ANYPARSE_PRIVATE=none` makes the gate skip `scrub` and `infra4`: that is right here.
   - The commit must hold everything the change needs, since only its patch leaves this machine: the arm records of its new tests (added with `apq add-element`), a kit the change re-records (`node bin/dev.js probe cli`), and a test for each place a new check is applied.
   - The last line of the commit message is exactly `Co-Authored-By: Claude <noreply@anthropic.com>`, whatever else a prompt asks for there, and no model is named anywhere in the message: this session may push no model's name, and the message leaves with the patch.
   - A gate row red on the base commit too (a test that needs a non-root user, for instance) is no fault of the slice: end BLOCKED naming it, with the proof from the base.

3. The line has `human_gate: look`: after a green gate and a MERGE verdict, or a FIXES list of text items that a prose-only round answered, the pipeline waits for its owner at `owner_look`. The owner's look is the normal end of a READY run, not a stop: go to step 5, without `--stopped`. Do not answer the wait, do not take `go`: nothing lands here.

4. A state that asks the parent (NEEDS-PARENT) is yours to answer when the prompt or the logs settle it (a retry, a skip it offers, a fix round for a row the branch owns). A design question, a red base or anything you would have to guess: stop there and go to step 5 with the exact text.

5. ALWAYS last, whatever happened: the result branch. One command collects the files, makes the patch, writes `{{RUN}}` and pushes. Line 1 of `{{RUN}}`, `RESULT: READY` or `RESULT: STOPPED <why>`, is the command's, from the gate record and the review: never write or change it yourself. `<wt>` is the slice's worktree (context key `wt`), its logs are `<wt>-logs`. When this session has not built `bin/dev.js`, run `haxe tools/dev.hxml` first. Before the command:
   - The commit message, `git -C <wt> log -1 --format=%B`. The command sends the commit with `Claude <noreply@anthropic.com>` as its one co-author, whatever its trailers name. When the message names a model anywhere else, write it without the name to a file outside the repository and run `git -C <wt> commit -q --amend --only -F <file>`. Amend the message alone, here and never earlier: the land compares the tree and its base with the gate's record, not the commit, so the gate and the review stay valid. Leave `tip` in `{{RECORD}}` as it is. A name in the message is no reason to leave the commit out: take the name out and send it, since the work exists only on this machine, which is deleted.
   - `<wt>-logs/{{REVIEW}}` is the reviewer's whole final report. Its last two lines must be these marks, the tip being the commit the reviewer read (of a MERGE the one the gate judged, `tip` in `{{RECORD}}`, not an amended one); add them, with the reviewer's own verdict, when the review step did not. Marks that stand are never rewritten: when the pipeline went from a FIXES list straight to `owner_look`, it left the proof in `<wt>-logs/prose-round`, and the command reads it there.
```
<!-- verdict MERGE -->
<!-- reviewed-tip <full sha> -->
```
   - Your account of the run, a file outside the repository without a `RESULT:` line: each on a line of its own and only when known, `review-rounds: <n>`, `tokens-worker: <n>`, `tokens-review: <n>` (plain numbers, no separators); then a table of the states passed (session, state, result, wall time), every breakage with its exact message, and what the gate skipped or waived.
```sh
node bin/dev.js cloud-result {{ID}} --wt <wt> --notes <account>
```
   Leave `--wt` out when the run made no worktree. When the run ended before `owner_look`, add `--stopped '<one line why>'`; without it the reason is what the files show. A stop of a run whose files prove it READY is not pushed at the first call: read the answer, and repeat the call only when something other than the owner's look keeps the commit from the land.
   If the push is refused, run the push command it prints, once; if that is refused too, say so with the exact message and print `{{RUN}}`.

Final message: the first line of `{{RUN}}`, the gate table and the breakages, under 40 lines.
