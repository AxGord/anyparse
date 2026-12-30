#!/bin/bash
# Prepares a Claude cloud machine for this repository. The setup script of the claude.ai environment only calls this
# file; README.md beside it says how. Shell, because it runs before Haxe is installed.
# It must work as a single downloaded file: read nothing from the repository.
# Argument: the directory a cloud session keeps the repository in, whether or not it is there yet.
set -eu -o pipefail

readonly LOG=/opt/cloud-setup.log
# As `node --version` prints it on the machine that lands: `dev land --cloud` refuses a gate that ran under another node.
readonly NODE_VERSION=v22.16.0
# The node a session's PATH finds first. The setup cannot change that PATH, so the pinned binary goes to this very place.
readonly SESSION_NODE=/opt/node22/bin/node
readonly HAXE_VERSION=4.3.7
readonly NEKO_VERSION=2.4.0
readonly HAXELIBS='utest:1.13.2 hxnodejs:12.2.0 hxjava:4.2.0'
readonly FORMATTER_URL=https://github.com/AxGord/haxe-formatter.git
readonly FORMATTER_BRANCH=feature/condition-wrapping
readonly ENGINE_URL=https://github.com/AxGord/claude-workflow.git
readonly ENGINE_FRESH_URL=https://raw.githubusercontent.com/AxGord/anyparse/main/tools/cloud/engine-fresh.sh
readonly POOL_BUDGET=4

# It replaces directories under /opt and the pool config in $HOME, which on a developer's machine are someone's own.
if [ "$(uname -s)" != Linux ] || [ "$(id -u)" != 0 ]; then
	echo 'cloud-setup: refused, this is not a cloud machine (needs Linux and root)' >&2
	exit 1
fi
readonly REPO=${1:?the directory of the repository on this machine}

step=start
downloads=$(mktemp -d)
started=$(date +%s)

say() { echo "cloud-setup: [$(($(date +%s) - started))s] $*"; }

record() { echo "$(date +%s) setup: $*" >> "$LOG"; }

finish() {
	local code=$? now
	now=$(date +%s)
	rm -rf "$downloads"
	if [ "$code" = 0 ]; then
		record "end epoch=$now elapsed=$((now - started))s status=ok"
		say 'done'
	else
		record "end epoch=$now elapsed=$((now - started))s status=failed step=$step"
		say "FAILED at step $step (exit $code)" >&2
	fi
}
trap finish EXIT

fetch() { curl -fsSL --retry 3 -o "$2" "$1"; }

# Whether the repository is on disk at this moment is one of the questions the log answers.
record_start() {
	local repo=absent head=-
	if [ -d "$REPO" ]; then
		repo=present
		head=$(git -c safe.directory="$REPO" -C "$REPO" rev-parse HEAD 2>/dev/null) || head=unknown
	fi
	record "start epoch=$started script=$(realpath "$0") repo=$repo head=$head"
	say "repository at $REPO: $repo, HEAD $head"
}

# Only the binary is replaced, never the tree around it: npm finds its global packages, Claude Code possibly among them,
# from where the node binary really lies. A rename puts it in place, because a running binary cannot be written over.
install_node() {
	local name=node-$NODE_VERSION-linux-x64 target found
	if [ ! -x "$SESSION_NODE" ]; then
		record "node: no $SESSION_NODE, $NODE_VERSION not installed"
		echo "cloud-setup: node: no $SESSION_NODE on this image, $NODE_VERSION not installed; land refuses gates of another node" >&2
		return
	fi
	if [ "$("$SESSION_NODE" --version 2>/dev/null || true)" = "$NODE_VERSION" ]; then
		say "node $NODE_VERSION: already there"
	else
		fetch "https://nodejs.org/dist/$NODE_VERSION/$name.tar.gz" "$downloads/$name.tar.gz"
		fetch "https://nodejs.org/dist/$NODE_VERSION/SHASUMS256.txt" "$downloads/SHASUMS256.txt"
		(cd "$downloads" && grep -F "  $name.tar.gz" SHASUMS256.txt | sha256sum -c --quiet -)
		tar xzf "$downloads/$name.tar.gz" -C "$downloads" "$name/bin/node"
		target=$(realpath "$SESSION_NODE")
		install -m 755 "$downloads/$name/bin/node" "$target.new"
		mv -f "$target.new" "$target"
		say "node $NODE_VERSION: installed as $target"
	fi
	found=$(command -v node || true)
	record "node: $SESSION_NODE is $("$SESSION_NODE" --version), PATH of the setup finds ${found:-none}"
}

install_haxe() {
	if [ "$(/opt/haxe/haxe --version 2>/dev/null || true)" = "$HAXE_VERSION" ]; then
		say "haxe $HAXE_VERSION: already there"
	else
		fetch "https://github.com/HaxeFoundation/haxe/releases/download/$HAXE_VERSION/haxe-$HAXE_VERSION-linux64.tar.gz" "$downloads/haxe.tgz"
		rm -rf /opt/haxe
		mkdir -p /opt/haxe
		tar xzf "$downloads/haxe.tgz" -C /opt/haxe --strip-components=1
		say "haxe $HAXE_VERSION: installed"
	fi
	ln -sf /opt/haxe/haxe /opt/haxe/haxelib /usr/local/bin/
}

install_neko() {
	if [ "$(cat /opt/neko/.version 2>/dev/null || true)" = "$NEKO_VERSION" ]; then
		say "neko $NEKO_VERSION: already there"
	else
		fetch "https://github.com/HaxeFoundation/neko/releases/download/v${NEKO_VERSION//./-}/neko-$NEKO_VERSION-linux64.tar.gz" "$downloads/neko.tgz"
		rm -rf /opt/neko
		mkdir -p /opt/neko
		tar xzf "$downloads/neko.tgz" -C /opt/neko --strip-components=1
		echo "$NEKO_VERSION" > /opt/neko/.version
		say "neko $NEKO_VERSION: installed"
	fi
	ln -sf /opt/neko/neko /usr/local/bin/
	echo /opt/neko > /etc/ld.so.conf.d/neko.conf
	ldconfig
}

# By curl: in one cloud session the haxelib client stopped at the redirect lib.haxe.org answers a download with. The cause
# is unknown; the same client passes that redirect on other machines.
install_haxelibs() {
	local lib name version zip
	export HAXE_STD_PATH=/opt/haxe/std
	mkdir -p /opt/haxelib
	haxelib setup /opt/haxelib > /dev/null
	for lib in $HAXELIBS; do
		name=${lib%%:*}
		version=${lib#*:}
		if [ "$(cat "/opt/haxelib/$name/.current" 2>/dev/null || true)" = "$version" ]; then
			say "haxelib $name $version: already there"
			continue
		fi
		zip="$name-${version//./,}.zip"
		fetch "https://lib.haxe.org/files/3.0/$zip" "$downloads/$zip"
		haxelib install "$downloads/$zip" --always --quiet
		say "haxelib $name $version: installed"
	done
}

clone_formatter() {
	rm -rf /opt/haxe-formatter
	git clone -q --depth 1 -b "$FORMATTER_BRANCH" "$FORMATTER_URL" /opt/haxe-formatter
	say "formatter fork: $FORMATTER_BRANCH at $(git -C /opt/haxe-formatter rev-parse --short HEAD)"
}

configure_pool() {
	mkdir -p "$HOME/.claude/workflow-pool"
	echo "budget: $POOL_BUDGET" > "$HOME/.claude/workflow-pool/config.yaml"
	say "workflow pool: budget $POOL_BUDGET"
}

# The link may dangle: the repository can arrive later, and its engine is built by the session.
link_apq() {
	ln -sfn "$REPO/bin/apq" /usr/local/bin/apq
	say "apq: /usr/local/bin/apq -> $REPO/bin/apq"
}

# The one update for the packages below. A failed update stops nothing by itself: the lists of the image may do.
update_packages() {
	if [ -x /usr/bin/rsync ] && [ -x /usr/bin/time ]; then return; fi
	apt-get update -qq || echo 'cloud-setup: apt-get update failed, going on with the lists of the image' >&2
}

# Required: `dev sibling-apply` copies a tree with it, so no gate of a session is green without it.
install_rsync() {
	if [ -x /usr/bin/rsync ]; then
		say 'rsync: already there'
	else
		apt-get install -y -qq rsync > /dev/null
		say 'rsync: installed'
	fi
}

# Optional: only the measurements of a probe need GNU time.
install_time() {
	if [ -x /usr/bin/time ]; then
		say 'GNU time: already there'
	elif apt-get install -y -qq time > /dev/null; then
		say 'GNU time: installed'
	else
		echo 'cloud-setup: GNU time: not installed' >&2
	fi
}

# A local marketplace, because the one in the engine's repository points at its release branch, not at master.
# The installed copy starts its server through engine-fresh.sh, which needs CLAUDE_CODE_REMOTE even where Claude Code gives
# servers a cut environment.
install_engine() {
	local market=/opt/wf-market began=$SECONDS
	rm -rf "$market"
	mkdir -p "$market/.claude-plugin"
	git clone -q --depth 1 -b master "$ENGINE_URL" "$market/workflow"
	(cd "$market/workflow" && npm ci --no-audit --no-fund --silent && npm run --silent build)
	record "engine: cloned and built in $((SECONDS - began))s"
	fetch "$ENGINE_FRESH_URL" "$market/engine-fresh.sh"
	cat > "$market/workflow/.mcp.json" <<-'JSON'
		{"mcpServers":{"wf":{"command":"bash","args":["/opt/wf-market/engine-fresh.sh"],"env":{"CLAUDE_CODE_REMOTE":"${CLAUDE_CODE_REMOTE:-}"}}}}
	JSON
	echo '{"name":"cloud-wf","owner":{"name":"AxGord"},"plugins":[{"name":"workflow","source":"./workflow"}]}' > "$market/.claude-plugin/marketplace.json"
	if claude plugin marketplace add "$market" && claude plugin install workflow@cloud-wf; then
		say "workflow plugin: installed from master at $(git -C "$market/workflow" rev-parse --short HEAD)"
	else
		echo 'cloud-setup: workflow plugin: install failed' >&2
	fi
}

record_start
for step in install_node install_haxe install_neko install_haxelibs clone_formatter configure_pool link_apq \
	update_packages install_rsync install_time install_engine; do
	"$step"
done
