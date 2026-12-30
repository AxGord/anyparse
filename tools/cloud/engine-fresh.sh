#!/bin/bash
# The command of the workflow plugin's server on a cloud machine: brings the engine that setup.sh installed to its public
# master, says in engine-state which commit the session got, then becomes the server. README.md beside it has the why.
# setup.sh puts a copy of this file beside the engine: read nothing from the repository.
# The server must start whatever happens here, so everything that can fail stays inside refresh.
set -u -o pipefail

readonly MARKET=${ENGINE_MARKET:-/opt/wf-market}
readonly ENGINE=$MARKET/workflow
readonly STATE=$MARKET/engine-state

# The first word is the answer: fresh, STALE or unknown.
say() { echo "$*" | tee "$STATE"; }

# Every step gets what is left of the one limit. A step with nothing left is not started: timeout reads 0 as no limit.
limited() {
	local left=$((limit - SECONDS))
	[ "$left" -gt 0 ] && timeout -k 1 "$left" "$@"
}

# With an unchanged lock file the packages of the installed engine are the right ones, and a copy needs no registry.
packages() {
	if cmp -s package-lock.json "$ENGINE/package-lock.json"; then
		limited cp -a "$ENGINE/node_modules" node_modules
	else
		limited npm ci --no-audit --no-fund --silent
	fi
}

# Built beside the installed copy and swapped in whole: a failed or cut build leaves the installed engine as it was.
# The installed .mcp.json is kept, because it names this script and the one of the clone does not.
build() {
	limited git clone -q --depth 1 -b master "$1" "$work/new" &&
		cd "$work/new" &&
		packages &&
		limited npm run --silent build &&
		cp "$ENGINE/.mcp.json" .mcp.json
}

swap() {
	mv "$ENGINE" "$work/old" || return 1
	mv "$work/new" "$ENGINE" && return 0
	mv "$work/old" "$ENGINE"
	return 1
}

refresh() (
	export GIT_TERMINAL_PROMPT=0
	SECONDS=0
	work=
	trap '[ -z "$work" ] || rm -rf "$work"' EXIT
	# A state of an earlier start must not pass for this one's.
	rm -f "$STATE"
	# Claude Code gives a server MCP_TIMEOUT to answer and does not try a late one again. The rest of that time is the
	# engine's own start.
	limit=$((${MCP_TIMEOUT:-30000} / 1000 - 10))

	url=
	if ! installed=$(git -C "$ENGINE" rev-parse HEAD 2>&1) || ! url=$(git -C "$ENGINE" remote get-url origin 2>&1); then
		say "unknown: the commit installed in $ENGINE could not be read: ${url:-$installed}"
		return
	fi
	if ! listed=$(limited git ls-remote "$url" refs/heads/master 2>&1) || [ -z "$listed" ]; then
		say "unknown: installed $installed, master could not be read: ${listed:-no answer in time, or no such branch}"
		return
	fi
	# The last line, because a warning of git may come before it.
	master=${listed##*$'\n'}
	master=${master%%[[:space:]]*}
	if [ "$installed" = "$master" ]; then
		say "fresh: $installed, equal to master"
		return
	fi

	if ! work=$(mktemp -d "$MARKET/.fresh.XXXXXX"); then
		say "STALE: installed $installed, master $master; no scratch directory in $MARKET"
	elif ! (build "$url") > "$work/log" 2>&1; then
		say "STALE: installed $installed, master $master; not built in ${SECONDS}s of ${limit}s: $(tail -n 5 "$work/log")"
	elif ! swap 2> "$work/log"; then
		say "STALE: installed $installed, master $master; the new build could not replace it: $(tail -n 5 "$work/log")"
	else
		say "fresh: $(git -C "$ENGINE" rev-parse HEAD), refreshed from $installed in ${SECONDS}s"
	fi
)

# Stdin and stdout belong to the server's protocol, and its first message may already be waiting.
[ "${CLAUDE_CODE_REMOTE:-}" != true ] || refresh < /dev/null >&2
# exec, because the engine takes its parent process for the session it serves.
exec node "$ENGINE/build/index.js"
