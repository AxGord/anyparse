CLOUD SLICE {{ID}}: take ONE queue line of this repository through its own workflow, `{{WORKFLOW}}`, up to a reviewed and fully gated commit, and return the result as a pushed branch. The commit is landed later on the owner's machine, never here.

You are the dispatcher and top session. You do not write the code yourself: the agents the workflow asks for do (recon, worker, reviewer), with the model and effort each prompt names.

Hard rules
- The ONLY push allowed is the result branch `cloud/{{ID}}-result` of step 5, once. Never push `main`, another branch or a tag, never force, never open a PR or an issue. Every agent you spawn gets this rule in its prompt.
- Never edit a workflow YAML, the engine (/opt/wf-market), hooks, settings or the trust record to get past a failure. Never fake a result or waive a red gate row on your own.
- Never run a gate, a battery, a land or the arms by hand: they are steps of the workflow.
- Wait by events only. An agent or a workflow command in the background wakes you when it ends: end your turn and wait. An agent's hand-back is its end: act on it at once, never wait for a second notice. No sleep loops, no polling. A gate may take hours on this machine: that is expected.

1. Preparation, in the repository's directory, which `git rev-parse --show-toplevel` prints and which is `<repo>` below (print each result and its wall time):
   - The workflow engine first, before anything is built: load the `mcp__plugin_workflow_wf__` tools (`ToolSearch` waits for a server that is still starting), then `cat /opt/wf-market/engine-state`. Its first word must be `fresh:`. When it is `STALE:` or `unknown:`, when there is no such file, or when the tools do not come, this session has not got the engine's master: go to step 5 at once. The first line of the file, which names the commits, goes into the reason of `RESULT: STOPPED`, the whole file below the table.
   - `node -v` must be the `NODE_VERSION` of `tools/cloud/setup.sh`; `node /opt/wf-market/workflow/build/trust-cli.js --list` must name `<repo>`. If either is wrong, go to step 5 and report it.
   - Full history: `git rev-parse --is-shallow-repository` must print `false`; otherwise `git fetch --unshallow origin main || git fetch --depth=1000000 origin main`, then `git rev-list --count HEAD` must count thousands.
   - The machine image holds an OLD local `main`, and the workflow measures the slice against it. Move it: `git fetch origin main && git checkout -B main origin/main`. Then `git rev-parse HEAD main origin/main` must print one commit three times, and `git status --short` must be empty. This clone is yours alone: a stale ref or leftover of this clone is yours to put right, here and later, without asking.
   - rsync: `command -v rsync || { apt-get update; apt-get install -y rsync; }`, then `rsync --version` must answer. Without it a test of the suite is red.
   - Build the tools once, before the next point and step 2, which need them: `haxe tools/dev.hxml`, `haxe bin/apq-js.hxml`, `haxe test-js.hxml`.
   - The queue: `node bin/dev.js cloud-take {{DIGEST}} --queue-cli /opt/wf-market/workflow/scripts/wf-queue`. It adds the task below, which it reads from this session's transcript, and prints `{{ID}} added, human_gate look`. Never add the line yourself and never retype it: a key lost on the way changes what the run does. When it finds no transcript, save this message's JSON block, its two fence lines included, to a file outside the repository and add `--brief <file>`; a changed block is refused. Any other refusal → step 5. Then `/opt/wf-market/workflow/scripts/wf-queue .claude/batch/queue.yaml --dry-run` must name the line as admitted.
```json
{{TASK}}
```

2. `mcp__plugin_workflow_wf__start({workflow: "{{WORKFLOW}}", cwd: "<repo>"})`. Drive this session YOURSELF, even when the answer hands you a DRIVER call: a driver agent has no Agent tool on this machine and cannot start the worker or the reviewer. Follow every prompt exactly, and spawn the agents it names with the model and effort it names. The claim step marks the queue: do not mark it first. After the claim read the line back: when its status is not `running`, `queue_mark` it so. Give the agents you start these notes:
   - The skills `apq` and `apq-write` do not exist on this machine. Read `docs/cli-query-tool.md` (search it, never read it whole) and `node bin/apq.js <command> --help`. Every read and edit of a .hx file goes through apq.
   - This machine has no Codex, no sibling project (a path in a home directory that the line names is not here) and no Windows VM. `ANYPARSE_PRIVATE=none` makes the gate skip `scrub` and `infra4`: that is right here.
   - The commit must hold everything the change needs, since only its patch leaves this machine: the arm records of its new tests (added with `apq add-element`), a kit the change re-records (`node bin/dev.js probe cli`), and a test for each place a new check is applied.
   - The last line of the commit message is exactly `Co-Authored-By: Claude <noreply@anthropic.com>`, whatever else a prompt asks for there, and no model is named anywhere in the message: this session may push no model's name, and the message leaves with the patch.
   - A gate row red on the base commit too (a test that needs a non-root user, for instance) is no fault of the slice: end BLOCKED naming it, with the proof from the base.

3. The line has `human_gate: look`: after a green gate and a MERGE verdict the pipeline stops at `owner_look`, waiting for its owner. THAT IS THE END OF THIS RUN. Do not answer the wait, do not take `go`: nothing lands here.

4. A state that asks the parent (NEEDS-PARENT) is yours to answer when the prompt or the logs settle it (a retry, a skip it offers, a fix round for a row the branch owns). A design question, a red base or anything you would have to guess: stop there and go to step 5 with the exact text.

5. ALWAYS last, whatever happened: the result branch. `<wt>` is the slice's worktree (context key `wt`), its logs are `<wt>-logs`. Collect the files; the patch is made whenever the slice is committed, in a STOPPED run too:
```sh
out=$(mktemp -d); wt=<wt>; echo "$out"
for f in {{LOG_FILES}}; do [ -f "$wt$f" ] && cp "$wt$f" "$out/"; done
trailer='Claude <noreply@anthropic.com>'
if [ "$(git -C "$wt" rev-list --count main..HEAD)" -gt 0 ]; then
  [ "$(git -C "$wt" log -1 --format='%(trailers:key=Co-Authored-By,valueonly,separator=|)')" = "$trailer" ] ||
    git -C "$wt" -c trailer.ifexists=replace commit -q --amend --only --no-edit --trailer "Co-Authored-By: $trailer"
  git -C "$wt" log -1 --format=%B
  git -C "$wt" format-patch -1 --stdout --binary > "$out/{{PATCH}}"
fi
```
   The block rewrites a trailer that names a model, then prints the message. When the message still names one, write it without the name to a file outside the repository, run `git -C <wt> commit -q --amend --only -F <file>` and make the patch again. Amend the message alone, here and never earlier: the land compares the tree and its base with the gate's record, not the commit, so the gate and the review stay valid. Leave `tip` in `{{RECORD}}` as it is.
   A name in the message is no reason to leave the patch out: take the name out and send it, since the work exists only on this machine, which is deleted. A file that still cannot be sent is named in `{{RUN}}` with the reason.
   `{{REVIEW}}` is the reviewer's whole final report. When the verdict is MERGE, its last two lines must be these marks, the tip being the commit the gate judged (`tip` in `{{RECORD}}`, not an amended one); add them when the review step did not:
```
<!-- verdict MERGE -->
<!-- reviewed-tip <full sha> -->
```
   Write `{{RUN}}` beside them: line 1 exactly `RESULT: READY` (gate green, verdict MERGE, no land) or `RESULT: STOPPED <one line why>`; then, each on a line of its own and only when known, `review-rounds: <n>`, `tokens-worker: <n>`, `tokens-review: <n>` (plain numbers, no separators); then a table of the states passed (session, state, result, wall time), every breakage with its exact message, and what the gate skipped or waived. Then push the files as a branch of its own, `<out>` being the directory printed above:
```sh
out=<out>; r=$(mktemp -d) && git worktree add --detach "$r/w" HEAD && cd "$r/w" && git checkout --orphan result && git rm -rqf . && cp "$out"/* . && git add -f . && git commit -qm "cloud result of {{ID}}" && git push origin "HEAD:refs/heads/cloud/{{ID}}-result"
```
   If the push is refused, say so with the exact message and print `{{RUN}}`.

Final message: the first line of `{{RUN}}`, the gate table and the breakages, under 40 lines.
