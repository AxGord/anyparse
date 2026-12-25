#!/bin/bash
# SessionStart hook of a cloud session: brings the workflow engine that setup.sh installed to its public master and prints
# the commit on disk. README.md beside it says what a session that is already starting gets of it.
# A session must start whatever happens here, so every path ends in exit 0 and a failure is only printed.
# Output goes to stdout: Claude Code shows the session only that stream of a hook that succeeds.
[ "${CLAUDE_CODE_REMOTE:-}" = true ] || exit 0
set -u -o pipefail

readonly MARKET=${ENGINE_MARKET:-/opt/wf-market}
readonly ENGINE=$MARKET/workflow
export GIT_TERMINAL_PROMPT=0

started=$(date +%s)
work=
trap '[ -z "$work" ] || rm -rf "$work"; exit 0' EXIT

say() { echo "workflow engine: $*"; }

# The limits of all steps together stay under the time Claude Code gives a hook.
limited() { timeout -k 5 "$@"; }

# Built beside the installed copy and swapped in whole: a failed or cut build leaves the installed engine as it was.
build() {
	limited 60 git clone -q --depth 1 -b master "$1" "$work/new" &&
		cd "$work/new" &&
		limited 180 npm ci --no-audit --no-fund --silent &&
		limited 90 npm run --silent build
}

swap() {
	mv "$ENGINE" "$work/old" || return 1
	mv "$work/new" "$ENGINE" && return 0
	mv "$work/old" "$ENGINE"
	return 1
}

if [ ! -e "$ENGINE" ]; then
	say "not installed in $ENGINE, nothing to refresh"
	exit 0
fi
url=
if ! installed=$(git -C "$ENGINE" rev-parse HEAD 2>&1) || ! url=$(git -C "$ENGINE" remote get-url origin 2>&1); then
	say "the commit installed in $ENGINE could not be read, freshness unknown: ${url:-$installed}"
	exit 0
fi
if ! listed=$(limited 30 git ls-remote "$url" refs/heads/master 2>&1) || [ -z "$listed" ]; then
	say "$installed; master could not be read, freshness unknown: ${listed:-no such branch}"
	exit 0
fi
# The last line, because a warning of git may come before it.
master=${listed##*$'\n'}
master=${master%%[[:space:]]*}
if [ "$installed" = "$master" ]; then
	say "$installed, equal to master"
	exit 0
fi

if ! work=$(mktemp -d "$MARKET/.fresh.XXXXXX"); then
	say "STALE at $installed, master is $master; no scratch directory in $MARKET"
elif ! (build "$url") > "$work/log" 2>&1; then
	say "STALE at $installed, master is $master; the refresh failed after $(($(date +%s) - started))s: $(tail -n 5 "$work/log")"
elif ! swap 2>> "$work/log"; then
	say "STALE at $installed, master is $master; the new build could not replace it: $(tail -n 5 "$work/log")"
else
	say "$(git -C "$ENGINE" rev-parse HEAD) on disk, refreshed from $installed in $(($(date +%s) - started))s;" \
		"the engine server of this session may still run the code of $installed until it is started again"
fi
