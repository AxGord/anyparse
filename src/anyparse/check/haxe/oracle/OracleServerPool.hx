package anyparse.check.haxe.oracle;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.haxe.oracle.CompilerDisplayOracle;
import anyparse.check.haxe.oracle.CompilerServer.ConnectResult;
import anyparse.core.EnvFlag;
import anyparse.core.PhaseTimings;
import anyparse.proc.PendingRuns;
import anyparse.proc.ProcessRun;
import anyparse.proc.ProcessSpawn;
import anyparse.proc.SpawnJob;
import anyparse.query.LintFixSafePass;

/**
 * One configuration's server in the pool: the port it listens on, the text every path the run may write had when the last
 * compile through it started (`null` for a path that could not be read), and the paths whose entry in `seen` was dropped
 * only so the next compile re-reads a module the server already holds (`positionsIn`).
 */
typedef PoolServer = { var port: Int; var seen: Map<String, Null<String>>; var reread: Array<String>; }

/** One question of `OracleServerPool.positionsIn`: the name at offset `at` of `content`. */
typedef PositionAsk = { content: String, at: Int };

/**
 * Milliseconds the pool waits on a server that says nothing: `answer` for the short requests (the whole readiness poll, an
 * invalidation), `compile` for one that types code (a compile, a position request).
 */
typedef PoolBounds = { answer: Int, compile: Int };

/**
 * The run's own `haxe --wait` servers, one per configuration, for the plain typechecks a `--fix` run repeats over trees
 * that differ by a file or two: the risky fix's covering compile, its bisect probes, the oracle-assisted batch. The one
 * answer to "which warm compiler server typechecks for this run".
 *
 * Started once the facts compiles are in (`LintOracleRun`), when the cores those took are free again, or at the run's
 * start when it starts none (`startsServersAtOnce`): each server's first compile runs in the background then, so the
 * first typecheck through it is already warm. Each lives as the one job of
 * its own background process batch (`PendingRuns`), so its driver ends it when the run ends (`stop`), when the pool
 * gives it up (`end`) and when `apq` itself is gone — and each is TETHERED to that driver (`SpawnJob.tethered`), so a
 * kill that takes the driver down with `apq` (a SIGKILL of their whole process group: a timed-out or stopped agent's
 * shell) takes the servers too, where it used to leave each one holding a whole compiled project with no owner. Never
 * kept past the run: `CompilerServer` is the persistent kind, for report mode. A server listens on a random loopback
 * port that a bind probe found free (`portIsFree`): `haxe --wait` exits at once on a port something else holds, and the
 * readiness poll would then be answered by that holder or by nothing.
 *
 * ## A warm answer is believed only when it is GREEN
 *
 * A server can answer a stale null-safety diagnostic for a module it restored from its cache, and even a module it types
 * afresh is typed against cached ones (`CompilerServer`'s class doc), so a warm rejection is never a verdict: the caller
 * compiles every configuration that did not answer green cold, in the configurations' order (`CompilerOracle`). A warm
 * acceptance is believed because every path the run may write and whose text moved since the server's last compile is
 * `server/invalidate`d before the compile — by CONTENT, never by modification time, which the server compares in whole
 * seconds while a `--fix` run writes and verifies inside one. A server whose tree moved by more paths than invalidating
 * them is worth is replaced by a fresh one instead (`renew`), which holds nothing to invalidate. So is a server whose tree
 * moved by a path no invalidation reaches: a file that appeared or vanished (an ambient import file) or one that is no
 * module (a file a macro reads).
 *
 * ## A server that stops answering
 *
 * No wait on a server is open-ended (`PoolBounds`): one that leaves a request unanswered past its bound is ended like one
 * that refused the connection, and its configuration is compiled cold from then on, with the same verdict.
 *
 * Declined with the report-mode warm path by `APQ_NO_ORACLE_SERVER`. A server holds its compiled project while it waits,
 * so the machine's memory (`ProcessSpawn.resident`) bounds how many start, the first configurations first; the compile
 * budget (`ProcessSpawn.parallelism`) bounds only how many of them compile at once.
 */
@:nullSafety(Strict) final class OracleServerPool {

	/** Output a server or a compile through it may write before the driver ends it: a compile's errors, as `CompilerOracle`. */
	private static inline final BUFFER: Int = 256 * 1024 * 1024;

	/** How many `server/invalidate` rounds a server is given to come up before it is given up on. */
	private static inline final READY_ATTEMPTS: Int = 40;

	/**
	 * How many moved paths a server is invalidated for before it is replaced by a fresh one instead (`renew`): the server
	 * answers invalidations one at a time, each a walk of everything it holds, so past this many a fresh server's first
	 * compile costs less than bringing the old one up to date.
	 */
	private static inline final RESTART_AT: Int = 32;

	/** The ending of a path the compiler loads as a module: the only files a `server/invalidate` of the path itself reaches. */
	private static final MODULE_EXTENSION: String = '.hx';

	/**
	 * The bounds of a run. An invalidation waits its turn behind others at its server and a collection of what the server holds
	 * may fall into it, so `answer` is a minute where a request alone takes a moment; `compile` is what any job of a batch gets.
	 */
	private static final BOUNDS: PoolBounds = { answer: 60 * 1000, compile: ProcessSpawn.JOB_BOUND };

	private final _servers: Map<String, PoolServer> = [];

	/** Each server's own batch, its one job the server, by configuration: ended by `stop`, or alone by `end`. */
	private final _batches: Map<String, PendingRuns> = [];

	/** The configurations whose warm compile was red only in files the run cannot write: they are compiled cold from then on. */
	private final _skipped: Array<String> = [];

	/** The configurations `_warming` compiles, in its jobs' order. */
	private final _warmed: Array<OracleConfig> = [];

	/** Every path the run may write, read afresh at each compile (`OracleRunMemo`'s list). */
	private final _written: () -> Array<String>;

	/** The next port a server may be tried on: random unless a caller names them, which a test does to hold one. */
	private final _candidate: () -> Int;

	/** How long a server may leave a request unanswered: `BOUNDS` unless a caller names its own, which a test does. */
	private final _bounds: PoolBounds;

	/** Whether `start` started the servers: the pool starts once per run. */
	private var _started: Bool = false;

	/** Each server's first compile, run in the background from `start`. */
	private var _warming: Null<PendingRuns> = null;

	public function new(written: () -> Array<String>, ?candidate: () -> Int, ?bounds: PoolBounds) {
		_written = written;
		_candidate = candidate ?? CompilerServer.randomPort;
		_bounds = bounds ?? BOUNDS;
	}

	/**
	 * Start one server per available configuration of `oracles` and its first compile in the background. A no-op once
	 * started or under `APQ_NO_ORACLE_SERVER`; only as many as the machine's memory holds, the first ones first.
	 */
	public function start(oracles: Array<OracleConfig>): Void {
		PhaseTimings.time('oracle servers start', startTimed.bind(oracles));
	}

	/**
	 * Each of `oracles` typechecked through its server, in order — null for one that has none, whose server stopped
	 * answering, or whose compile could not be told from a refused connection. Every path the run may write whose text
	 * moved since the server's last compile is invalidated first. The compiles overlap; none stops another.
	 */
	public function compile(oracles: Array<OracleConfig>): Array<Null<ProcessRun>> {
		return PhaseTimings.measure('oracle warm compile', compileTimed.bind(oracles));
	}

	/** `positionsIn` for one name in one configuration. */
	public function positionIn(oracle: OracleConfig, file: String, content: String, at: Int): Null<TypeReplyPosition> {
		final answers: Null<Array<Null<TypeReplyPosition>>> = positionsIn([oracle], file, [[{ content: content, at: at }]])[0];
		return answers == null ? null : answers[0];
	}

	/** Whether any server of the pool answers compiles. */
	public function running(): Bool {
		return _servers.keys().hasNext();
	}

	/** End every server and any compile still warming one. */
	public function stop(): Void {
		_warming?.cancel();
		for (batch in _batches) batch.cancel();
		_batches.clear();
		_servers.clear();
	}

	/**
	 * For each of `oracles`, where its server says the declaration of the name is written at each of its `asks`, an ask's
	 * `content` read as the text of `file` in place of its bytes on disk (`CompilerDisplayOracle.positionsOver`); null for a
	 * configuration the pool holds no server for or whose server left a request unanswered, and a null answer where the
	 * compiler names none. As before a compile, every path the run may write whose text moved is dropped first, and then
	 * `file` itself, whose cached module the server would answer from instead of a text handed in; one drop serves every
	 * ask, since the compiler keeps no module it typed from a handed-in text. `file` then counts as moved, so the next
	 * compile re-reads it. The servers are asked at once, each configuration's asks interleaved with the others'.
	 */
	public function positionsIn(
		oracles: Array<OracleConfig>, file: String, asks: Array<Array<PositionAsk>>
	): Array<Null<Array<Null<TypeReplyPosition>>>> {
		final out: Array<Null<Array<Null<TypeReplyPosition>>>> = [ for (_ in oracles) null ];
		#if nodejs
		final held: Array<Int> = [ for (i in 0...oracles.length) if (_servers.exists(keyOf(oracles[i]))) i ];
		if (held.length == 0) return out;
		settle();
		final now: Map<String, Null<String>> = texts();
		for (i in held) renew(oracles[i], now);
		final asked: Array<Int> = [ for (i in held) if (_servers.exists(keyOf(oracles[i]))) i ];
		final unheard: Array<Int> = invalidate(oracles, asked, now, [file]);
		// a server that did not take every invalidation may hold a text that is gone: it answers nothing from here on
		for (i in unheard) end(oracles[i]);
		final requests: Array<PositionRequest> = [];
		final owners: Array<{ oracle: Int, ask: Int }> = [];
		for (owner in interleaved([ for (i in asked) if (!unheard.contains(i)) i ], asks)) {
			final server: Null<PoolServer> = _servers[keyOf(oracles[owner.oracle])];
			if (server == null) continue;
			// every ask about `file` is answered from the text handed in, so the next compile re-reads its disk bytes
			server.seen = [ for (path => text in now) if (path != file) path => text ];
			server.reread = [file];
			requests.push(requestOf(server.port, oracles[owner.oracle], asks[owner.oracle][owner.ask]));
			owners.push(owner);
			out[owner.oracle] ??= [ for (_ in asks[owner.oracle]) null ];
		}
		final answers: Array<PositionAnswer> = CompilerDisplayOracle.positionsOver(file, requests, _bounds.compile);
		for (k => owner in owners) {
			final row: Null<Array<Null<TypeReplyPosition>>> = out[owner.oracle];
			if (row != null) row[owner.ask] = answers[k].position;
		}
		for (k => owner in owners) if (!answers[k].heard) {
			end(oracles[owner.oracle]);
			out[owner.oracle] = null;
		}
		#end
		return out;
	}

	/** `start`, untimed. */
	private function startTimed(oracles: Array<OracleConfig>): Void {
		#if nodejs
		if (_started || EnvFlag.isSet('APQ_NO_ORACLE_SERVER')) return;
		final available: Array<OracleConfig> = [];
		for (o in oracles) if (o.unavailable == null && !available.exists(u -> keyOf(u) == keyOf(o))) available.push(o);
		final usable: Array<OracleConfig> = available.slice(0, ProcessSpawn.resident());
		if (usable.length == 0) return;
		_started = true;
		final ports: Array<Int> = [];
		final serving: Array<OracleConfig> = [];
		final servers: Array<PendingRuns> = [];
		for (o in usable) {
			final port: Null<Int> = freePort(ports);
			if (port == null) continue;
			ports.push(port);
			serving.push(o);
			final server: PendingRuns = serve(port, o);
			servers.push(server);
			_batches[keyOf(o)] = server;
		}
		final snapshot: Map<String, Null<String>> = texts();
		final warm: Array<SpawnJob> = [];
		for (i => o in serving) {
			if (ready(ports[i], o, servers[i]))
				_servers[keyOf(o)] = { port: ports[i], seen: snapshot, reread: [] };
			else if (servers[i].running())
				end(o);
			else
				bringUp(o, ports, snapshot);
			final up: Null<PoolServer> = _servers[keyOf(o)];
			if (up == null) continue;
			warm.push(compileJob(up.port, o));
			_warmed.push(o);
		}
		_warming = ProcessSpawn.startAll(warm, BUFFER, ProcessSpawn.parallelism());
		#end
	}

	/** `compile`, untimed. */
	private function compileTimed(oracles: Array<OracleConfig>): Array<Null<ProcessRun>> {
		final out: Array<Null<ProcessRun>> = [ for (_ in oracles) null ];
		#if nodejs
		if (!_servers.keys().hasNext()) return out;
		settle();
		final now: Map<String, Null<String>> = texts();
		// a skipped server is never compiled through, so its drift from `now` is no reason to replace it
		for (oracle in oracles) if (!_skipped.contains(keyOf(oracle))) renew(oracle, now);
		final asked: Array<Int> = [
			for (i in 0...oracles.length) if (_servers.exists(keyOf(oracles[i])) && !_skipped.contains(keyOf(oracles[i]))) i
		];
		final unheard: Array<Int> = invalidate(oracles, asked, now, []);
		// a server that did not take every invalidation may hold a text that is gone: it answers nothing from here on
		for (i in unheard) end(oracles[i]);
		final compiled: Array<Int> = [ for (i in asked) if (!unheard.contains(i)) i ];
		final runs: Array<ProcessRun> = ProcessSpawn.runAll([ for (i in compiled) {
			final server: Null<PoolServer> = _servers[keyOf(oracles[i])];
			server == null ? { args: [], cwd: oracles[i].dir } : compileJob(server.port, oracles[i]);
		} ], BUFFER, ProcessSpawn.parallelism());
		for (k in 0...compiled.length) {
			final i: Int = compiled[k];
			final server: Null<PoolServer> = _servers[keyOf(oracles[i])];
			if (server != null) {
				server.seen = now;
				server.reread = [];
			}
			final run: ProcessRun = runs[k];
			if (refused(run)) {
				end(oracles[i]);
			} else {
				out[i] = run;
				if (redOutside(run, now)) _skipped.push(keyOf(oracles[i]));
			}
		}
		#end
		return out;
	}

	/** The text of every path the run may write, read now; null for one that cannot be read (a deleted file). */
	private function texts(): Map<String, Null<String>> {
		final out: Map<String, Null<String>> = [];
		for (path in _written()) if (!out.exists(path)) out[path] = try sys.io.File.getContent(path) catch (exception: haxe.Exception) null;
		return out;
	}

	/**
	 * Replace `oracle`'s server by a fresh one when more paths moved since its last compile than `RESTART_AT`, or when a
	 * moved path is one an invalidation cannot reach (`unreachable`). A fresh server holds no module yet, so it has nothing
	 * to invalidate: its first compile reads the tree as it is `now`.
	 */
	private function renew(oracle: OracleConfig, now: Map<String, Null<String>>): Void {
		final server: Null<PoolServer> = _servers[keyOf(oracle)];
		if (server == null) return;
		final changed: Array<String> = moved(server.seen, now);
		if (changed.length <= RESTART_AT && !changed.exists(path -> unreachable(server, now, path))) return;
		PhaseTimings.time('oracle server restart', restart.bind(oracle, now));
	}

	/** `renew`'s replacement: `oracle` left with a fresh server on a free port, or with none. */
	private function restart(oracle: OracleConfig, now: Map<String, Null<String>>): Void {
		bringUp(oracle, [], now);
	}

	/**
	 * Brings `oracle`'s server up on a port `freePort` gives, past `taken`, ending whatever it had first. A server that exited
	 * lost its port after the probe and another port may hold; one that lives and does not answer is this configuration's own
	 * failure, which no other port mends, so it ends the search.
	 */
	private function bringUp(oracle: OracleConfig, taken: Array<Int>, seen: Map<String, Null<String>>): Void {
		for (_ in 0...CompilerServer.MAX_PORT_ATTEMPTS) {
			end(oracle);
			final free: Null<Int> = freePort(taken);
			if (free == null) return;
			final port: Int = free;
			final server: PendingRuns = serve(port, oracle);
			_batches[keyOf(oracle)] = server;
			if (ready(port, oracle, server)) {
				_servers[keyOf(oracle)] = { port: port, seen: seen, reread: [] };
				return;
			}
			if (server.running()) break;
		}
		end(oracle);
	}

	/** End `oracle`'s server: it answers nothing from here on, and the compiled project it holds is freed. */
	private function end(oracle: OracleConfig): Void {
		_batches[keyOf(oracle)]?.cancel();
		_batches.remove(keyOf(oracle));
		_servers.remove(keyOf(oracle));
	}

	/** `CompilerServer.freePort` over `taken` and the ports the pool's own servers listen on. */
	private function freePort(taken: Array<Int>): Null<Int> {
		return CompilerServer.freePort(taken.concat([ for (server in _servers) server.port ]), _candidate);
	}

	/**
	 * Every path whose text in `now` moved since the last compile through the server of each `oracles[i]`, `i` in `asked`,
	 * invalidated on that server, and every path of `dropped` with them; the indices whose server did not take every one.
	 */
	private function invalidate(
		oracles: Array<OracleConfig>, asked: Array<Int>, now: Map<String, Null<String>>, dropped: Array<String>
	): Array<Int> {
		final invalidations: Array<{ index: Int, job: SpawnJob }> = [];
		for (i in asked) {
			final oracle: OracleConfig = oracles[i];
			final server: Null<PoolServer> = _servers[keyOf(oracle)];
			if (server != null)
				for (path in moved(server.seen, now).concat(dropped))
					for (job in invalidation(server, oracle, path, _bounds.answer)) invalidations.push({ index: i, job: job });
		}
		final replies: Array<ProcessRun> = ProcessSpawn.runAll(
			invalidations.map(v -> v.job), BUFFER, ProcessSpawn.parallelism(), false, CompilerServer.batchBound(_bounds.answer)
		);
		final unheard: Array<Int> = [];
		for (k => asking in invalidations)
			if (!CompilerServer.isServerReply(replies[k].out + replies[k].err) && !unheard.contains(asking.index))
				unheard.push(asking.index);
		return unheard;
	}

	/** Whether the server on `port` answers a display request, within `PoolBounds.answer` in all and a bounded number of tries. */
	private function ready(port: Int, oracle: OracleConfig, server: PendingRuns): Bool {
		return answers(
			server, _bounds.answer,
			left ->
				CompilerServer.connect(
					port, oracle.hxml, oracle.dir, ['--display', CompilerServer.invalidateRequest(oracle.hxml)], oracle.defines, null, left
				)
		);
	}

	/** The client run of a typecheck of `oracle` through the server on `port`. */
	private function compileJob(port: Int, oracle: OracleConfig): SpawnJob {
		return {
			args: CompilerServer.connectArgs(port, oracle.hxml, ['--no-output'], oracle.defines),
			cwd: oracle.dir,
			timeout: _bounds.compile
		};
	}

	/**
	 * Waits for the servers' first compiles and ends each server whose compile brought no verdict: the next one would wait on
	 * it as long again. Asked again it changes nothing: the batch keeps its answer, and an ended server never comes back.
	 */
	private function settle(): Void {
		final warming: Null<PendingRuns> = _warming;
		if (warming != null) for (k => run in warming.await()) if (refused(run)) end(_warmed[k]);
	}

	/**
	 * Each ask of each of `oracles` (indices into `asks`), every configuration's first ask before any one's second, so the
	 * requests the compile budget overlaps are spread over the servers instead of queued at one. PURE.
	 */
	public static function interleaved(oracles: Array<Int>, asks: Array<Array<PositionAsk>>): Array<{ oracle: Int, ask: Int }> {
		final out: Array<{ oracle: Int, ask: Int }> = [];
		var depth: Int = 0;
		for (i in oracles) depth = asks[i].length > depth ? asks[i].length : depth;
		for (j in 0...depth) for (i in oracles) if (j < asks[i].length) out.push({ oracle: i, ask: j });
		return out;
	}

	private static inline function keyOf(oracle: OracleConfig): String {
		return OracleDeclaration.oracleKey(oracle);
	}

	/** The paths whose text in `now` is not the one in `seen` — a path in only one of them included. */
	private static function moved(seen: Map<String, Null<String>>, now: Map<String, Null<String>>): Array<String> {
		final out: Array<String> = [ for (path => text in now) if (!seen.exists(path) || seen[path] != text) path ];
		for (path in seen.keys()) if (!now.exists(path)) out.push(path);
		return out;
	}

	/**
	 * The `server/invalidate` requests dropping `path` from `server`, the server of `oracle`: one per name the server may hold
	 * the module by, so a file reached through a `-lib` dev path that spells a symlink is dropped as well.
	 */
	private static function invalidation(server: PoolServer, oracle: OracleConfig, path: String, bound: Int): Array<SpawnJob> {
		return [
			for (request in CompilerServer.invalidateRequests(path)) {
				args: CompilerServer.connectArgs(server.port, oracle.hxml, ['--display', request], oracle.defines),
				cwd: oracle.dir,
				timeout: bound
			}
		];
	}

	/**
	 * Whether `run` failed with diagnostics that blame files and none of them a path the run may write (`now`): a server's
	 * stale view of the rest of the project, which the next warm compile repeats and no edit of the run mends.
	 */
	private static function redOutside(run: ProcessRun, now: Map<String, Null<String>>): Bool {
		if (run.status == null || run.status == 0) return false;
		final errors: String = run.out + run.err;
		return LintFixSafePass.errorFiles(errors).length > 0
			&& ![ for (path in now.keys()) path ].exists(path -> LintFixSafePass.blames(errors, path));
	}

	/** Whether `run` never reached a server: the client's own refusal, which is no verdict. */
	private static function refused(run: ProcessRun): Bool {
		final text: String = run.out + run.err;
		return run.status == null || text.indexOf('Couldn\'t connect') != -1 || text.indexOf('Could not connect') != -1;
	}

	/** `oracle`'s server on `port`, started as the one job of its own batch, so it can be ended alone (`end`). */
	private static function serve(port: Int, oracle: OracleConfig): PendingRuns {
		return ProcessSpawn.startAll([{ args: ['--wait', '$port'], cwd: oracle.dir, tethered: true }], BUFFER, 1);
	}

	/** The display request of `ask` to `oracle`'s server on `port`. */
	private static function requestOf(port: Int, oracle: OracleConfig, ask: PositionAsk): PositionRequest {
		return {
			port: port,
			hxml: oracle.hxml,
			cwd: oracle.dir,
			defines: oracle.defines,
			content: ask.content,
			at: ask.at
		};
	}

	/**
	 * Polls `ask` until a server reply, while `server` runs and for `bound` milliseconds in all, each ask given what is `left` of
	 * them: a server that exited never answers, and one that holds an ask to the end has none left to give. A null is a client that
	 * did not run, which says nothing about the server, so it does not end the poll.
	 */
	private static function answers(server: PendingRuns, bound: Int, ask: (left: Int) -> Null<ConnectResult>): Bool {
		#if nodejs
		final until: Float = Date.now().getTime() + bound;
		for (_ in 0...READY_ATTEMPTS) {
			// an ask handed no time would have no limit at all: `spawnSync` reads a zero timeout as none
			final left: Int = Math.ceil(until - Date.now().getTime());
			if (left <= 0) return false;
			if (!server.running()) return false;
			final reply: Null<ConnectResult> = ask(left);
			if (reply != null && CompilerServer.isServerReply(reply.output)) return true;
			js.node.ChildProcess.spawnSync('sleep', ['0.1']);
		}
		#end
		return false;
	}

	/**
	 * Whether the move of `path` since the server's last compile is one `server/invalidate` cannot deliver: a file that
	 * appeared or vanished, which no module the server holds depends on and so none is dropped for (an ambient import file, a
	 * module in front of the one a name resolved to), or a file that is no module, which a macro may have read behind the
	 * compiler's back. A module the server holds and only re-reads is neither.
	 */
	private static function unreachable(server: PoolServer, now: Map<String, Null<String>>, path: String): Bool {
		return !server.reread.contains(path) && ((server.seen[path] == null) != (now[path] == null) || !path.endsWith(MODULE_EXTENSION));
	}

}
