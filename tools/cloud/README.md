# Cloud environment setup

`setup.sh` prepares a Claude cloud machine for this repository. The setup script field of the claude.ai environment
holds only the lines below, so a change to the setup is reviewed here instead of being typed into the dialog. `repo` is
the directory a cloud session keeps the repository in; the dialog knows it, the script takes it as its argument.

```bash
#!/bin/bash
set -e
repo=<directory of the repository>
s=$repo/tools/cloud/setup.sh; [ -f "$s" ] || s=/opt/cloud-setup.sh
echo "$(date +%s) dialog: runs $s" >> /opt/cloud-setup.log
[ "$s" != /opt/cloud-setup.sh ] || curl -fsSL -o "$s" https://raw.githubusercontent.com/AxGord/anyparse/main/tools/cloud/setup.sh
bash "$s" "$repo"
```

The repository's own copy runs when it is on disk at that moment; otherwise the file comes from `main` on GitHub. An
uploaded copy of the repository may arrive after the setup, so `setup.sh` reads nothing from the repository.

## What it installs

| Step | Result |
|---|---|
| node | the exact version `NODE_VERSION` of `setup.sh` names, checked against the checksums of nodejs.org, in place of the binary `/opt/node22/bin/node`; npm and the global packages beside it stay |
| Haxe, neko | `/opt/haxe`, `/opt/neko`, linked into `/usr/local/bin` |
| haxelibs | utest, hxnodejs and hxjava in `/opt/haxelib`; all three at the versions of `.github/workflows/ci.yml`, kept equal by hand (no test compares the two files) |
| formatter fork | `/opt/haxe-formatter`, the corpus the battery reads |
| workflow pool | the budget in `$HOME/.claude/workflow-pool/config.yaml` |
| `apq` | `/usr/local/bin/apq`, a link to the repository's `bin/apq`; it works once the session has built the engine |
| rsync | `/usr/bin/rsync`; required, a failure stops the setup at the step `install_rsync` |
| GNU time | `/usr/bin/time`; optional, a failure is only reported |
| workflow plugin | the engine's `master`, built in `/opt/wf-market` and installed as `workflow@cloud-wf`; a failed plugin install is only reported, a failed clone or build stops the setup |

It runs again safely: what has its version is kept, the two clones are taken anew. It refuses to run anywhere but on
Linux as root, because it replaces directories under `/opt` and the pool config.

## The node version

`dev land --cloud` takes a gate only when it ran under the node of the machine that lands. `NODE_VERSION` in `setup.sh`
is the one place that names the version. After a node update on the landing machine the land refuses the next cloud gate
and prints both versions: set `NODE_VERSION` to the one it calls this machine's, push `main`, and have the snapshot
rebuilt (§ Caching and the log).

A session's `PATH` finds `/opt/node22/bin` first and the setup cannot change it, so the pinned binary replaces the one
there. On an image without that file nothing is replaced: the setup prints it, writes it to the log and goes on.

## Keeping the engine at master

The snapshot keeps the workflow engine of the day it was taken. `engine-fresh.sh` is a `SessionStart` hook for that: it
compares the installed commit with the public `master`, builds a newer one beside the installed copy, swaps it in and
prints the commit either way. It exits at once unless `CLAUDE_CODE_REMOTE` is `true`, which Claude Code sets only in a
cloud session. It never stops a session: a failed refresh prints `STALE`, both commits and the cause, and leaves the
installed engine as it was. No plugin update is needed after it, because a plugin of a local marketplace is loaded from
its own directory.

It runs when `.claude/settings.json` of this repository holds this entry (the file is ignored by git, so it is added
with `git add -f`):

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "startup|resume",
        "hooks": [
          {
            "type": "command",
            "command": "if [ \"$CLAUDE_CODE_REMOTE\" = true ]; then bash \"$CLAUDE_PROJECT_DIR/tools/cloud/engine-fresh.sh\"; fi",
            "timeout": 420
          }
        ]
      }
    ]
  }
}
```

**The session that refreshed the engine runs a mix of both versions.** Claude Code starts the plugin's server and reads
its agents and skills without waiting for the hook, so the server keeps the old code until it is started again. What is
read from the plugin's directory later is new: its hook commands and the scripts its workflows run at once, the bundled
workflow templates when the server next reloads them. A new cloud session starts from the snapshot again, so the refresh
does not reach it. The new engine is loaded whole when Claude Code starts again on the same machine. The printed message
says which engine the session started with, and whether it was behind.

## The brief of a session

`node bin/dev.js cloud-brief <ID>` prints what a cloud session is told for one line of the queue: `brief.md` of this
directory with the line as the task the session adds to its own queue. The brief alone goes to stdout; `--out <file>`
writes it there instead and prints the path. The queue is the main checkout's, from any worktree (`--queue <file>` names
another).

`brief.md` says only what is true of this project: the preparation, the workflow to run, what the machine lacks, and the
result. Its marks are filled by `dev.CloudBrief`, which takes the names of the returned files from the code that reads
them. A mark that nothing fills is refused.

The task is the line with its notes, stopped before the land by `human_gate: look`. Its `after:` and
`on_end_tell_parent:` stay behind: the session's queue holds that line alone. Exit 1, with the reason on stderr, for a
line that is unknown, names another workflow or repository, has no difficulty, has a `sweep:` command or a note written
as a text block, or matches the private-names list (`--private-names <file>`, or `ANYPARSE_SCRUB_LIST`), because the
result comes back on a public branch. Without a list that check is skipped, and stderr says so.

The session does not copy the task by hand: `node bin/dev.js cloud-take <digest>`, a step of the brief, reads the brief
from the session's transcript (or from `--brief <file>`), takes the one task with the digest the brief names, and adds it
through the queue CLI. A task that changed on the way has another digest and is refused, exit 1.

Starting the session and waiting for `cloud/<ID>-result` belong to the workflow engine. What happens to the result:
`docs/testing.md`, "A commit gated in a cloud session lands on that gate's record".

## What stays in the environment settings

- The workflow engine's trust record for the repository's directory. The user writes it in the dialog; it never enters this
  repository, where an agent could edit it.
- The environment variables, which the setup script does not see: `ANYPARSE_HXFORMAT_FORK=/opt/haxe-formatter`,
  `ANYPARSE_PRIVATE=none`, `HAXE_STD_PATH=/opt/haxe/std`, `NEKOPATH=/opt/neko`, `MCP_TOOL_TIMEOUT`.
- The allowed hosts. The setup needs `lib.haxe.org` and `haxelib-files.haxe.org` beside the package managers, GitHub and
  `nodejs.org`, which the default list holds.

## Caching and the log

The machine is snapshotted after a setup of under about five minutes, and later sessions start from the snapshot. A
change to the dialog text or to the allowed hosts rebuilds it, and so does its age (about two days). A commit to
`setup.sh` does not: to apply one at once, change the dialog text, for example a comment
([docs](https://code.claude.com/docs/en/cloud-environments#environment-caching)).

`/opt/cloud-setup.log` holds, for each run, which file ran, the start and end epoch, the elapsed seconds, whether the
repository was on disk and at which commit, the node a session will find, and the step a failed run stopped at. Its times are older than the session
when the session started from a snapshot.
