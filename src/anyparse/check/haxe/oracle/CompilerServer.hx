package anyparse.check.haxe.oracle;

import anyparse.core.TempScratch;
import anyparse.grammar.json.JsonFormat;
import anyparse.proc.ProcessSpawn;
import anyparse.query.FileIdentity;
import anyparse.query.OracleProvider.OracleOutcome;
import haxe.crypto.Md5;
import haxe.io.Path;
#if nodejs
import js.node.Buffer;
#end

/**
 * One `haxe --connect` round trip: the client's exit status (null when the spawn
 * produced none) and its combined stdout + stderr. The typed narrowing of the raw
 * spawn result, so no `Dynamic` crosses back out of the process boundary.
 */
typedef ConnectResult = { var status: Null<Int>; var output: String; }

/**
 * A PERSISTENT Haxe compilation server shared by every `apq` process working on one
 * project — the warm path of the report-mode compiler oracle. `CompilerOracle` spawns
 * a fresh `haxe <hxml> --no-output` per lint run; the same typecheck through a server
 * that already holds the compiled modules costs only what changed underneath it.
 *
 * On THIS project the warm path buys nothing: a macro-heavy build re-runs its `@:build`
 * macros on the server too, so there is little left for the server to restore, and with
 * the always-red warm verdict below the server bought a SECOND full typecheck and nothing
 * else. This project therefore sets `compilerOracleServer: false`. The class stays — the
 * win is real on a project whose modules the server can actually keep.
 *
 * The server is spawned DETACHED and deliberately outlives the process that started it —
 * that is the whole point, since a server warmed and killed inside one run would only
 * add cost. It is recorded in a state file under the OS temp dir keyed by the (hxml, cwd, defines) triple — one server per
 * CONFIGURATION, since a server holds the modules of the build it was warmed for — and `stopShared` is its explicit teardown.
 *
 * Opt-in per project through the `apq.json` `compilerOracleServer` key, and
 * declinable process-wide with `APQ_NO_ORACLE_SERVER` — a daemon that outlives the run
 * is a bigger commitment than the typecheck the `compilerOracle` key asks for, so it is
 * never implied by that key alone.
 *
 * ## Every failure falls back, never guesses
 *
 * `typecheck` returns null for EVERY condition it cannot answer under — nothing
 * recorded, a dead pid, no free port, a server that never came up, an unreachable port,
 * a client that produced no status. The caller then runs the cold `CompilerOracle`, so
 * the warm path can only ever be faster, never a different verdict.
 *
 * ## Why the port is proved before it is believed
 *
 * An UNRELATED process listening on the port accepts `--connect`, and the compiler
 * client then exits 0 having compiled nothing (an `nc` listener on a project that does
 * NOT typecheck is reported green). Trusting that exit status would silently disable the
 * whole gate. So before any verdict is believed the port must answer a
 * `server/invalidate` display request with a JSON-RPC reply (`isServerReply`), which
 * only a real compilation server produces.
 *
 * ## Why linted files are invalidated first
 *
 * The compilation server decides a module is stale by comparing modification times at
 * ONE-SECOND granularity, so a write landing in the same second as the compile that read
 * the file is invisible — and stays invisible for as long as the file is not written
 * again in a later second. This is not a one-second window: it FREEZES that module at
 * its previous content indefinitely, and a broken build is then reported as clean. Every
 * linted path whose modification second is at or after the last compile is therefore
 * `server/invalidate`d first, which fixes the verdict with no wait at all. Past
 * `MAX_INVALIDATIONS` files one fresh full compile costs less than the round trips, so
 * the recorded server is reaped and rebuilt instead.
 *
 * A file OUTSIDE the linted set, written in the same second as the last compile, stays a
 * residual: a report run never reads it, so nothing can know it changed. It costs one
 * run's oracle line and self-corrects as soon as that file is touched again in a later
 * second or the server is restarted.
 *
 * ## Never post-write verification
 *
 * The `--fix` risky-fix path (`FixVerifier`) writes files and then asks whether the
 * project still compiles — the exact question the granularity above cannot answer
 * honestly, since the write and the verify fall in the same second by construction. It
 * stays on the cold `CompilerOracle`, a new process reading current bytes every time.
 * The same reason `CompilerDisplayOracle` restricts its own server to read-only queries.
 *
 * ## A warm REJECTION is not believed on its own
 *
 * A compilation server can re-emit a stale null-safety diagnostic for a module it restored
 * from cache instead of recompiling (on this project a `sys` extern whose declared non-null
 * `String` reads as nullable off the cache makes every fully-cached recompile spuriously red
 * while the cold compile is green). The caller therefore re-runs a warm rejection COLD
 * before reporting it (`Cli.reportOracleVerdict`), so this class can only ever change what a
 * verdict COSTS.
 *
 * ## Target
 *
 * Everything here is `#if nodejs` (the target `apq` ships on): `spawn` for the detached
 * server, `spawnSync` for each `--connect`. On any other target the warm path is simply
 * unavailable (null) and the cold oracle answers, so the class type-checks everywhere
 * while only the nodejs path runs.
 */
@:nullSafety(Strict) final class CompilerServer {

	/** How many whole bring-ups (spawn, then warm) a server is given before the caller gets none. */
	public static inline final MAX_PORT_ATTEMPTS: Int = 8;

	/** Total warm typechecks this process — the counter tests read to prove the no-key gate. */
	public static var invocations(default, null): Int = 0;

	/**
	 * Random server port range: `[PORT_BASE, PORT_BASE + PORT_SPAN)`, below the ports Linux (from 32768) and macOS (from 49152)
	 * hand to outgoing connections. A client polling a server that has not bound its port yet can be given that very port as its
	 * own: TCP then connects the socket to itself, and the client reads its own request back and waits forever.
	 */
	private static inline final PORT_BASE: Int = 20000;

	private static inline final PORT_SPAN: Int = 12000;

	/** How many candidate ports `freePort` draws before it reports none. */
	private static inline final PORT_PROBES: Int = 8;

	/** Exits 1 when the loopback port named by its last argument cannot be bound — the bind `haxe --wait` makes first. */
	private static inline final BIND_PROBE: String = 'const n=Number(process.argv[process.argv.length-1]);'
		+ 'require("net").createServer().once("error",()=>process.exit(1))'
		+ '.listen(n,"127.0.0.1",function(){this.close(()=>process.exit(0))})';

	/** Warm poll budget: short-spaced `--connect` attempts that let a freshly spawned server boot and finish its first full compile. */
	private static inline final MAX_WARM_ATTEMPTS: Int = 40;

	/**
	 * Stale-file budget: past this many possibly-stale linted files a fresh full compile
	 * costs less than a `server/invalidate` round trip each, so the recorded server is
	 * reaped and a new one started instead — the break-even of one round trip against a cold
	 * compile on this project.
	 */
	private static inline final MAX_INVALIDATIONS: Int = 128;

	/** The encoding every text crossing the client process boundary is read and written in. */
	private static inline final UTF8: String = 'utf8';

	/** The width of the length prefix a `-D display-stdin` client reads before the display file's text. */
	private static inline final STDIN_LENGTH_BYTES: Int = 4;

	/** Milliseconds per second — the compilation server compares modification times in whole seconds. */
	private static inline final MS_PER_SECOND: Float = 1000;

	/**
	 * Milliseconds a batch of requests is granted as a whole when each is granted `bound`. Requests queue at the server they
	 * go to, so without it a server that answers none would cost `bound` once per round of the batch.
	 */
	public static inline function batchBound(bound: Int): Int {
		return 2 * bound;
	}

	/**
	 * Typecheck `hxml` (compiled from `cwd`, under `defines`) through the project's shared warm
	 * server, or null when the warm path could not be used — the caller then falls back to
	 * `CompilerOracle.typecheck`, whose verdict a null here promises to be equivalent to.
	 * `paths` are the files the caller is linting: every one of them modified since the
	 * last compile through this server is invalidated first (see the class doc).
	 *
	 * The `defines` reach both the state file's key and every `--connect` this server is driven
	 * with: a server warmed under one configuration holds that configuration's modules, so
	 * letting a second configuration reuse it would answer its question with the first's build.
	 */
	public static function typecheck(
		hxml: String, cwd: Null<String>, paths: Array<String>, ?defines: Array<String>, ?candidate: () -> Int
	): Null<OracleOutcome> {
		#if nodejs
		final flags: Array<String> = defines ?? [];
		final ready: Null<ServerState> = reuse(hxml, cwd, paths, flags) ?? startServer(hxml, cwd, flags, candidate);
		if (ready == null) return null;
		invocations++;
		final startedAt: Int = nowSeconds();
		final res: Null<ConnectResult> = connect(ready.port, hxml, cwd, ['--no-output'], flags);
		if (res == null || isConnectRefusal(res)) return null;
		// The watermark only moves for a compile that RAN to a status: a client killed
		// mid-compile leaves the server holding whatever it had read, which the next run
		// must still treat as possibly stale.
		final outcome: OracleOutcome = switch res.status {
			case null: return null;
			case 0: Confirmed;
			case _: Rejected(res.output.trim());
		};
		writeState(hxml, cwd, { port: ready.port, pid: ready.pid, compiledAt: startedAt }, flags);
		return outcome;
		#else
		return null;
		#end
	}

	/**
	 * Kill the server recorded for `hxml`/`cwd` and forget it — the explicit teardown for
	 * a caller that must not leave a daemon behind (a test fixture, a machine being
	 * cleaned up). A no-op when nothing is recorded.
	 */
	public static function stopShared(hxml: String, cwd: Null<String>, ?defines: Array<String>): Void {
		#if nodejs
		final state: Null<ServerState> = readState(hxml, cwd, defines);
		if (state != null && isOurServer(state.pid, state.port)) killPid(state.pid);
		final path: String = stateFile(hxml, cwd, defines);
		if (sys.FileSystem.exists(path)) deleteState(path);
		#end
	}

	/**
	 * Where the shared server for `hxml` (compiled from `cwd` under `defines`) is recorded — one
	 * file per configuration under the OS temp dir, keyed by a digest of the triple so two
	 * checkouts, two build files in one checkout, or two define sets over one build file never
	 * share a server. Public because it is also how a human finds the pid of a daemon to stop.
	 */
	public static function stateFile(hxml: String, cwd: Null<String>, ?defines: Array<String>): String {
		#if nodejs
		final key: String = OracleDeclaration.oracleKey({ hxml: absolute(hxml), dir: cwd, defines: defines ?? [] });
		return Path.join([TempScratch.root(), 'apq-oracle-${Md5.encode(key)}.json']);
		#else
		return '';
		#end
	}

	/**
	 * The `server/invalidate` display request for `file`: the server drops its cached module of that file, and its reply
	 * proves a compilation server answered (`isServerReply`). The file is named by its realpath — see `invalidationOf`.
	 */
	public static function invalidateRequest(file: String): String {
		return #if nodejs invalidationOf(FileIdentity.realPath(file)) #else '' #end;
	}

	/**
	 * The `server/invalidate` requests that drop `file` under every name the server may hold its module by: its realpath, and
	 * the path as given, which is how the compiler keeps a module reached through a `-lib` whose dev path spells a symlink.
	 * A server answers a request for a name it holds no module under as it answers any other, so every one is sent.
	 */
	public static function invalidateRequests(file: String): Array<String> {
		return #if nodejs FileIdentity.spellings(file).map(invalidationOf) #else [] #end;
	}

	/**
	 * Whether `raw` is a display-protocol reply — the marker that a real Haxe compilation
	 * server, rather than an unrelated listener that merely accepted the connection, is on
	 * the port. PURE: no process, unit-testable.
	 */
	public static function isServerReply(raw: String): Bool {
		// The REQUEST also carries `"jsonrpc"`, so that marker alone is satisfied by any
		// listener that echoes its input — the very shape this guard exists to reject. A
		// reply is what carries a `result` or an `error`.
		return raw.indexOf('"jsonrpc"') != -1 && (raw.indexOf('"result"') != -1 || raw.indexOf('"error"') != -1);
	}

	/**
	 * One `haxe <connectArgs(port, hxml, extra, defines)>` round trip run from `cwd`, narrowed to a
	 * `ConnectResult`, or null when the client could not be launched at all (no `haxe` on
	 * PATH) or was still waiting after `bound` milliseconds and was ended; none is no limit.
	 * The shared process primitive of every warm-server consumer.
	 *
	 * Where the defines go, and why, is `connectArgs`'s contract. A non-null `stdin` is handed to the
	 * client as the display file's text (`displayStdin`); the caller adds `-D display-stdin` to `extra`.
	 */
	public static function connect(
		port: Int, hxml: String, cwd: Null<String>, extra: Array<String>, ?defines: Array<String>, ?stdin: String, ?bound: Int
	): Null<ConnectResult> {
		#if nodejs
		try {
			final res: js.node.ChildProcess.ChildProcessSpawnSyncResult = js.node.ChildProcess.spawnSync(
				'haxe', connectArgs(port, hxml, extra, defines ?? []),
				{
					encoding: UTF8,
					env: ProcessSpawn.childEnv(),
					cwd: cwd,
					input: stdin == null ? null : displayStdin(stdin),
					timeout: bound
				}
			);
			return res.error == null ? { status: res.status, output: text(res.stdout) + text(res.stderr) } : null;
		} catch (exception: haxe.Exception) {
			return null;
		}
		#else
		return null;
		#end
	}

	/**
	 * The client argument vector for one `--connect` round trip — pure, so the placement is
	 * assertable without a compiler.
	 *
	 * A COMPILE carries its defines after `--connect` and ahead of `--each`, so the server spreads them to every arm for the
	 * reason `CompilerOracle.oracleArgs` gives; written ahead of `--connect`, a define before `--each` reaches no arm and the
	 * gated code goes untyped. A `--display` request must NOT spread: `--each` turns it into a per-arm batch that prints no
	 * reply at all (a type query and a `server/invalidate` alike answer empty with status 0), so its defines lead the hxml bare.
	 * On a multi-arm hxml every arm receives the request and the FIRST one answers it (a later arm replies `No completion point
	 * was found`), and a leading define reaches exactly that first arm — so the reply is the first arm's, under these defines.
	 */
	public static function connectArgs(port: Int, hxml: String, extra: Array<String>, defines: Array<String>): Array<String> {
		final lead: Array<String> = CompilerOracle.defineFlags(defines);
		final connect: Array<String> = ['--connect', '$port'];
		return lead.length == 0 || extra.contains('--display')
			? lead.concat(connect).concat([hxml]).concat(extra)
			: connect.concat(lead).concat(['--each', hxml]).concat(extra);
	}

	/**
	 * Poll `--connect` until the server answers (its first real connect drives the initial
	 * full compile and blocks until it finishes) or the boot budget is spent. True only for a real compilation
	 * server (`invalidate`): any other listener that accepts the connection is not one. A client that
	 * cannot be launched at all fails immediately rather than burning the whole budget on a
	 * machine that simply has no compiler.
	 */
	public static function warm(port: Int, hxml: String, cwd: Null<String>, ?defines: Array<String>): Bool {
		#if nodejs
		var attempt: Int = 0;
		while (attempt < MAX_WARM_ATTEMPTS) {
			attempt++;
			final res: Null<ConnectResult> = connect(port, hxml, cwd, ['--no-output'], defines);
			if (res == null) return false;
			if (!isConnectRefusal(res)) return invalidate(port, hxml, cwd, hxml, defines ?? []);
			sleep();
		}
		return false;
		#else
		return false;
		#end
	}

	/**
	 * A port a `haxe --wait` server may take: the first of `PORT_PROBES` draws of `candidate` (random in the server range
	 * unless a caller names them, which a test does to hold one) that is not in `taken` and that `portIsFree`; null when none
	 * qualified, so the caller starts no server rather than one that cannot bind. The one answer to "which port may a
	 * compilation server take" — the shared server, the display oracle, the pool and a mutation slot all ask it.
	 */
	public static function freePort(taken: Array<Int>, ?candidate: () -> Int): Null<Int> {
		final draw: () -> Int = candidate ?? randomPort;
		for (_ in 0...PORT_PROBES) {
			final port: Int = draw();
			if (!taken.contains(port) && portIsFree(port)) return port;
		}
		return null;
	}

	/** A port drawn at random from the server range. */
	public static function randomPort(): Int {
		return PORT_BASE + Std.random(PORT_SPAN);
	}

	/**
	 * Whether `haxe --wait` can bind `port` on the loopback now. A listener already there
	 * makes the server exit at once, and the readiness poll would then be answered by that
	 * listener or by nothing. A probe that cannot run says free: `warm` and the pool's `ready` are the verdict on a server
	 * that does not come up, and refusing would leave a machine that cannot run the probe with no warm server at all.
	 */
	public static function portIsFree(port: Int): Bool {
		#if nodejs
		final res: js.node.ChildProcess.ChildProcessSpawnSyncResult = js.node.ChildProcess.spawnSync(
			js.Node.process.execPath, ['-e', BIND_PROBE, '$port'], { stdio: 'ignore' }
		);
		return res.status != 1;
		#else
		return true;
		#end
	}

	/**
	 * Spawn `haxe --wait <port>` DETACHED with its streams discarded — the shared server
	 * outlives this process by design. Null when the spawn itself threw. A server that must
	 * NOT outlive its run is a tethered `ProcessSpawn` job instead (`CompilerDisplayOracle`).
	 */
	private static function spawnServer(port: Int): Dynamic {
		#if nodejs
		try {
			final opts: Dynamic = { detached: true, stdio: 'ignore', env: ProcessSpawn.childEnv() };
			return js.node.ChildProcess.spawn('haxe', ['--wait', '$port'], opts);
		} catch (exception: haxe.Exception) {
			return null;
		}
		#else
		return null;
		#end
	}

	/** Reap a spawned server handle. Idempotent and exception-safe. */
	private static function killChild(child: Dynamic): Void {
		#if nodejs
		// child.kill() does not throw for an already-dead process (it returns false) — no guard needed.
		child?.kill();
		#end
	}

	#if nodejs
	/**
	 * Ask the server to drop its cached module for `file`, and confirm the answer came from
	 * a compilation server at all. False when the port answered as something else — the
	 * check that keeps a stray listener from passing for a warm server.
	 */
	public static function invalidate(port: Int, hxml: String, cwd: Null<String>, file: String, defines: Array<String>): Bool {
		final res: Null<ConnectResult> = connect(port, hxml, cwd, ['--display', invalidateRequest(file)], defines);
		return res != null && isServerReply(res.output);
	}

	/**
	 * `content` framed as the client reads it under `-D display-stdin`: a little-endian 32-bit byte length, then a `\x01`
	 * and the text — the server takes what follows `\x01` as the display file's source instead of the bytes on disk.
	 */
	public static function displayStdin(content: String): Buffer {
		final body: Buffer = Buffer.from('\x01$content', UTF8);
		final head: Buffer = Buffer.alloc(STDIN_LENGTH_BYTES);
		head.writeInt32LE(body.length, 0);
		return Buffer.concat([head, body]);
	}

	/**
	 * The recorded server when it is still alive AND still answers as a Haxe compilation
	 * server, with every possibly-stale linted file invalidated first. Null when there is
	 * no usable server: nothing recorded, the process is gone, the port answers as
	 * something else, or so many files changed that a fresh server is cheaper — that last
	 * case reaps the recorded one so the caller starts over.
	 */
	private static function reuse(hxml: String, cwd: Null<String>, paths: Array<String>, defines: Array<String>): Null<ServerState> {
		final state: Null<ServerState> = readState(hxml, cwd, defines);
		if (state == null || !isOurServer(state.pid, state.port)) return null;
		final stale: Array<String> = staleFiles(paths, state.compiledAt);
		if (stale.length > MAX_INVALIDATIONS) {
			killPid(state.pid);
			return null;
		}
		// With nothing to invalidate the hxml stands in as the probe: `server/invalidate` on
		// a path that is not a module is a no-op which still proves a Haxe server answers.
		final probes: Array<String> = stale.length > 0 ? stale : [hxml];
		// A server that is alive but no longer answers as one is reaped rather than left
		// behind: `startServer` would otherwise spawn its replacement and overwrite the only
		// record of it, orphaning a process holding a whole compiled project.
		for (p in probes) if (!invalidate(state.port, hxml, cwd, p, defines)) {
			killPid(state.pid);
			return null;
		}
		return state;
	}

	/**
	 * Spawn a DETACHED server on a free random port, drive its first full compile, record
	 * it and return the handle — or null when no port worked. The process deliberately
	 * outlives this one, so it is unref'd rather than reaped; the record is written as soon
	 * as the server exists, so a run that dies later still leaves it discoverable.
	 */
	private static function startServer(hxml: String, cwd: Null<String>, defines: Array<String>, ?candidate: () -> Int): Null<ServerState> {
		var attempt: Int = 0;
		while (attempt < MAX_PORT_ATTEMPTS) {
			attempt++;
			final startedAt: Int = nowSeconds();
			final free: Null<Int> = freePort([], candidate);
			if (free == null) return null;
			final port: Int = free;
			final child: Dynamic = spawnServer(port);
			if (child == null) continue;
			final spawnedPid: Null<Int> = child.pid;
			if (spawnedPid != null && warm(port, hxml, cwd, defines)) {
				final pid: Int = spawnedPid;
				final state: ServerState = { port: port, pid: pid, compiledAt: startedAt };
				writeState(hxml, cwd, state, defines);
				// A record that did not land would orphan the daemon the moment this process
				// exits — nothing else knows its pid — so an unwritable temp dir reaps it here.
				if (sys.FileSystem.exists(stateFile(hxml, cwd, defines))) {
					child.unref();
					return state;
				}
			}
			killChild(child);
		}
		return null;
	}

	/**
	 * The `server/invalidate` request for the module the server registered under `name`, with the two characters a JSON
	 * string cannot carry raw escaped. A server answers a well-formed reply either way and does nothing when `name` is not
	 * the one it holds the module under, so an unresolved form of a realpath-registered module disables the staleness guard
	 * with no diagnostic at all (macOS `$TMPDIR` = `/var/folders/…` → `/private/var/folders/…`).
	 */
	private static function invalidationOf(name: String): String {
		return '{"jsonrpc":"2.0","id":1,"method":"server/invalidate","params":{"file":"'
			+ name.replace('\\', '\\\\').replace('"', '\\"')
			+ '"}}';
	}

	/**
	 * The `paths` whose modification SECOND is at or after `compiledAt` — the ones the
	 * server's one-second granularity may still be holding at their previous content. A
	 * path that cannot be stat'ed counts as just-written, the conservative direction.
	 */
	private static function staleFiles(paths: Array<String>, compiledAt: Int): Array<String> {
		return [ for (p in paths) if (modifiedSecond(p) >= compiledAt) p ];
	}

	/** `path`'s modification time in whole seconds, or now when it cannot be stat'ed. */
	private static function modifiedSecond(path: String): Int {
		return try Std.int(sys.FileSystem.stat(path).mtime.getTime() / MS_PER_SECOND) catch (exception: haxe.Exception) nowSeconds();
	}

	/** Wall clock in whole seconds — the unit the compilation server's staleness comparison works in. */
	private static function nowSeconds(): Int {
		return Std.int(Date.now().getTime() / MS_PER_SECOND);
	}

	/**
	 * The recorded server for `hxml`/`cwd`, or null when nothing is recorded or the record is
	 * unreadable / incomplete. Every field is checked, `compiledAt` included: with no watermark
	 * the staleness guard would silently pass over every file instead of failing loudly.
	 */
	private static function readState(hxml: String, cwd: Null<String>, ?defines: Array<String>): Null<ServerState> {
		final path: String = stateFile(hxml, cwd, defines);
		if (!sys.FileSystem.exists(path)) return null;
		final state: Null<ServerState> = try ServerStateParser.parse(sys.io.File.getContent(path)) catch (exception: haxe.Exception) null;
		return state != null && state.port > 0 && state.pid > 0 && state.compiledAt > 0 ? state : null;
	}

	/** Record `state` as the shared server for `hxml`/`cwd`. */
	private static function writeState(hxml: String, cwd: Null<String>, state: ServerState, ?defines: Array<String>): Void {
		final text: String = ServerStateWriter.write(state, JsonFormat.instance.compactWriteOptions);
		try sys.io.File.saveContent(stateFile(hxml, cwd, defines), text) catch (_exception: haxe.Exception) {
			// A temp dir we cannot write to only costs the next run a fresh server, never a verdict.
		}
	}

	/** Forget the record at `path`. */
	private static function deleteState(path: String): Void {
		try sys.FileSystem.deleteFile(path) catch (_exception: haxe.Exception) {
			// A record we cannot delete is re-validated, and replaced, on the next run anyway.
		}
	}

	/**
	 * Whether `pid` is still running AND is still the `haxe --wait <port>` that was recorded.
	 * A bare liveness probe is not enough: a record outliving its server (a reboot, a long-lived
	 * temp dir) points at a RECYCLED pid, and this class kills what it believes it owns.
	 */
	private static function isOurServer(pid: Int, port: Int): Bool {
		final res: Dynamic = js.node.ChildProcess.spawnSync('ps', ['-p', '$pid', '-o', 'command='], { encoding: UTF8 });
		return text(res.stdout).indexOf('--wait $port') != -1;
	}

	/**
	 * Terminate a recorded server. Spawned rather than signalled in-process
	 * so an already-exited pid is a silent no-op instead of a throw.
	 */
	private static function killPid(pid: Int): Void {
		js.node.ChildProcess.spawnSync('kill', ['$pid']);
	}

	/**
	 * Whether the client never reached a listener on the port — the fatal a dead or
	 * not-yet-listening server produces. Both spellings the compiler has shipped are
	 * matched, since the message is the only signal the client gives.
	 */
	private static function isConnectRefusal(res: ConnectResult): Bool {
		return res.output.indexOf('Couldn\'t connect') != -1 || res.output.indexOf('Could not connect') != -1;
	}

	/** Poll pause between `--connect` attempts while a freshly spawned server boots. */
	private static function sleep(): Void {
		// spawnSync reports a missing/failed `sleep` through its result, never a throw — a tighter poll is harmless.
		js.node.ChildProcess.spawnSync('sleep', ['0.3']);
	}

	/** Coerce a possibly-null spawn stream field (Buffer|String under utf8) to a String. */
	private static function text(value: Dynamic): String {
		return value == null ? '' : '$value';
	}

	/** `file` resolved against the process cwd (node-normalised, NOT symlink-followed), or `file` on failure. */
	private static function absolute(file: String): String {
		return try sys.FileSystem.absolutePath(file) catch (exception: haxe.Exception) file;
	}
	#end

}
