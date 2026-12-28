package unit.check.haxe.oracle;

import anyparse.check.haxe.oracle.OracleRunMemo;
import anyparse.check.haxe.oracle.OracleServerPool;
import anyparse.proc.PendingRuns;
import anyparse.proc.ProcessSpawn;
import anyparse.proc.Sleep;

/**
 * A warm server that accepts a request and never answers it does not hold the run: each wait on it has a bound, the server
 * is ended, and the verdict is the cold compile's.
 */
final class OracleServerSilenceTest extends Test {

	#if nodejs
	/** What a test's pool grants every wait: far under the patience of a `SilentServer`. */
	private static inline final BOUND: Int = 4000;

	/** More paths, or asks, than the two jobs `queued` lets run at once can put to a mute server inside one batch's bound. */
	private static inline final QUEUED: Int = 12;

	/** The build file of a tree's one configuration, and of the first of two. */
	private static inline final FIRST: String = 'build.hxml';

	/** The build file of the second configuration. */
	private static inline final SECOND: String = 'second.hxml';

	/** A tree a cold compile rejects, while the canned answers of a `SilentServer` read as a green warm one. */
	private static final BROKEN: String = 'class Main {\n\tstatic function main() {\n\t\tnope();\n\t}\n}\n';
	#end

	/** The readiness poll of a server that answers nothing at all. */
	@:pin('control')
	@:killer('M-SERVER-CONNECT-UNBOUNDED')
	public function testAServerThatNeverAnswersDoesNotHoldTheRun(): Void {
		#if nodejs
		against((server, pool, oracles, _) -> {
			server.mute('');
			pool.start(oracles);
			abandoned(server, pool);
			rejectedCold(oracles);
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** A poll with no time left asks nothing: a client handed none would wait without a limit. */
	@:pin('control')
	@:killer('M-POOL-POLL-OUTLIVES-ITS-BOUND')
	@:access(anyparse.check.haxe.oracle.OracleServerPool)
	public function testAPollWithNoTimeAsksNothing(): Void {
		#if nodejs
		living(server -> {
			var asked: Int = 0;
			Assert.isFalse(OracleServerPool.answers(server, 0, _ -> {
				asked++;
				return null;
			}));
			Assert.equals(0, asked);
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** An ask that ends without a reply leaves the poll what is left of its bound, not the bound again. */
	@:pin('control')
	@:killer('M-POOL-POLL-OUTLIVES-ITS-BOUND')
	@:access(anyparse.check.haxe.oracle.OracleServerPool)
	public function testTheReadinessPollIsBoundedAsAWhole(): Void {
		#if nodejs
		final given: Array<Int> = [];
		living(server -> {
			Assert.isFalse(
				OracleServerPool.answers(server, 500, left -> {
					given.push(left);
					Sleep.pause(600);
					return null;
				}),
				'no reply came'
			);
			Assert.equals(1, given.length, 'the first ask took all there was');
			Assert.isTrue(given[0] <= 500, 'and was given no more than the bound');
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** A server that came up and then holds the invalidation of a moved path. */
	@:pin('control')
	@:killer('M-POOL-INVALIDATION-UNBOUNDED')
	public function testAServerThatHoldsAnInvalidationIsEnded(): Void {
		#if nodejs
		against((server, pool, oracles, root) -> {
			up(pool, oracles);
			server.mute('server/invalidate');
			sys.io.File.saveContent('$root/Main.hx', '$BROKEN\n');
			rejectedCold(oracles);
			abandoned(server, pool);
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** The invalidations that queue behind a held one are not each waited for in turn. */
	@:pin('control')
	@:killer('M-POOL-INVALIDATIONS-WAIT-IN-TURN')
	public function testInvalidationsQueuedAtAMuteServerShareABound(): Void {
		#if nodejs
		queued(against.bind((server, pool, oracles, root) -> {
			up(pool, oracles);
			server.mute('server/invalidate');
			for (k in 0...QUEUED) sys.io.File.saveContent('$root/pad$k.hx', 'class pad$k {}\n');
			Assert.isNull(pool.compile(oracles)[0], 'nothing answers');
			abandoned(server, pool);
			Assert.isTrue(server.held() < QUEUED, 'the batch ended before every invalidation had its own wait');
		}));
		#else
		Assert.pass('non-node target');
		#end
	}

	/** A server that came up, warmed, and then holds a compile. */
	@:pin('control')
	@:killer('M-POOL-COMPILE-UNBOUNDED')
	public function testAServerThatHoldsACompileIsEnded(): Void {
		#if nodejs
		against((server, pool, oracles, _) -> {
			up(pool, oracles);
			server.mute('--no-output');
			rejectedCold(oracles);
			abandoned(server, pool);
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** A server that holds its first compile is ended when that is read, so no second compile waits on it. */
	@:pin('control')
	@:killer('M-POOL-COMPILES-AFTER-A-HELD-WARMING')
	public function testAServerThatHoldsItsFirstCompileIsAskedForNoOther(): Void {
		#if nodejs
		against((server, pool, oracles, _) -> {
			server.mute('--no-output');
			pool.start(oracles);
			Assert.isTrue(pool.running(), 'the server answers the readiness poll');
			var tries: Int = 0;
			while (server.held() == 0 && ++tries < 30) Sleep.pause(100);
			Assert.equals(1, server.held(), 'the first compile runs before any is asked for');
			rejectedCold(oracles);
			abandoned(server, pool);
			Assert.equals(1, server.held(), 'one compile was held, its first');
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** A server that holds a position request names no position and is ended, so no later compile waits on it. */
	@:pin('control')
	@:killer('M-DISPLAY-POSITION-UNBOUNDED')
	@:killer('M-POOL-KEEPS-A-SERVER-MUTE-TO-POSITIONS')
	public function testAServerThatHoldsAPositionRequestIsEnded(): Void {
		#if nodejs
		against((server, pool, oracles, root) -> {
			up(pool, oracles);
			server.mute('@position');
			Assert.same([null], pool.positionsIn(oracles, '$root/Main.hx', [[{ content: BROKEN, at: BROKEN.indexOf('nope') }]]));
			abandoned(server, pool);
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** The same shared bound for the asks of one position round. */
	@:pin('control')
	@:killer('M-DISPLAY-POSITIONS-WAIT-IN-TURN')
	public function testPositionRequestsQueuedAtAMuteServerShareABound(): Void {
		#if nodejs
		queued(against.bind((server, pool, oracles, root) -> {
			up(pool, oracles);
			server.mute('@position');
			final ask: PositionAsk = { content: BROKEN, at: BROKEN.indexOf('nope') };
			Assert.same([null], pool.positionsIn(oracles, '$root/Main.hx', [[ for (_ in 0...QUEUED) ask ]]));
			abandoned(server, pool);
			Assert.isTrue(server.held() < QUEUED, 'the batch ended before every ask had its own wait');
		}));
		#else
		Assert.pass('non-node target');
		#end
	}

	/** Of two configurations the one whose server holds a compile is compiled cold; the other keeps its own. */
	@:pin('control')
	@:killer('M-POOL-HELD-COMPILE-ENDS-THE-FIRST')
	public function testAHeldCompileCostsOnlyItsOwnServer(): Void {
		#if nodejs
		secondHolds('$SECOND\n--no-output', (pool, oracles, _) -> Assert.same([0, null], statuses(pool, oracles)));
		#else
		Assert.pass('non-node target');
		#end
	}

	/** The same for a held invalidation: only its own server may hold a text that is gone. */
	@:pin('control')
	@:killer('M-POOL-HELD-INVALIDATION-ENDS-THE-FIRST')
	public function testAHeldInvalidationCostsOnlyItsOwnServer(): Void {
		#if nodejs
		secondHolds('}}\n$SECOND', (pool, oracles, root) -> {
			sys.io.File.saveContent('$root/Main.hx', '$BROKEN\n');
			Assert.same([0, null], statuses(pool, oracles));
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** The same for a held position request: the other configuration's row still answers its ask. */
	@:pin('control')
	@:killer('M-POOL-HELD-POSITION-ENDS-THE-FIRST')
	public function testAHeldPositionRequestCostsOnlyItsOwnServer(): Void {
		#if nodejs
		secondHolds('$SECOND\n-D\ndisplay-stdin', (pool, oracles, root) -> {
			final ask: PositionAsk = { content: BROKEN, at: BROKEN.indexOf('nope') };
			Assert.same([[null], null], pool.positionsIn(oracles, '$root/Main.hx', [[ask], [ask]]));
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** The same for a held FIRST compile, which the pool reads before the first one it is asked for. */
	@:pin('control')
	@:killer('M-POOL-HELD-WARMING-ENDS-THE-FIRST')
	public function testAHeldFirstCompileCostsOnlyItsOwnServer(): Void {
		#if nodejs
		over([FIRST, SECOND], (server, pool, oracles, _) -> {
			server.mute('$SECOND\n--no-output');
			pool.start(oracles);
			onlyTheFirstServes(server, pool, oracles);
		});
		#else
		Assert.pass('non-node target');
		#end
	}

	/** A pool nobody hands bounds to has them: a minute for an answer, and for a compile what any job of a batch is granted. */
	@:pin('guard')
	@:access(anyparse.check.haxe.oracle.OracleServerPool)
	public function testARunsOwnPoolIsBounded(): Void {
		Assert.same({ answer: 60000, compile: ProcessSpawn.JOB_BOUND }, new OracleServerPool(() -> [])._bounds);
	}

	#if nodejs
	/** `body` run beside a process that lives and says nothing, as the batch a pool keeps for a server. */
	private static function living(body: PendingRuns -> Void): Void {
		final server: PendingRuns = ProcessSpawn.startAll([{
			cmd: js.Node.process.execPath,
			args: ['-e', 'setTimeout(()=>{},60000)'],
			cwd: null,
			tethered: true
		}], 1024, 1);
		CliFixture.always(server.cancel, body.bind(server));
	}

	/** `over` one configuration. */
	private static function against(
		body: (server: SilentServer, pool: OracleServerPool, oracles: Array<OracleConfig>, root: String) -> Void
	): Void {
		over([FIRST], body);
	}

	/**
	 * `body` over the pool of a run on a one-module tree it may write, `BROKEN`, compiled by each of `builds`, whose servers are
	 * `SilentServer`s. The tree is named by its real path, so one moved path is one invalidation.
	 */
	private static function over(
		builds: Array<String>, body: (server: SilentServer, pool: OracleServerPool, oracles: Array<OracleConfig>, root: String) -> Void
	): Void {
		SilentServer.serving(server -> {
			final root: String = sys.FileSystem.fullPath(CliFixture.writeTree(
				'apq_silence',
				[{ name: 'Main.hx', source: BROKEN }]
					.concat(builds.map(build -> { name: build, source: '-cp .\n-main Main\n--js out.js\n' }))
					.concat([ for (k in 0...QUEUED) { name: 'pad$k.hx', source: '' } ])
			));
			final written: Array<String> = ['$root/Main.hx'].concat([ for (k in 0...QUEUED) '$root/pad$k.hx' ]);
			final memo: OracleRunMemo = new OracleRunMemo(false, () -> written, null, { answer: BOUND, compile: BOUND });
			final oracles: Array<OracleConfig> = OracleRunMemo.attach(
				[ for (build in builds) { hxml: build, dir: root, defines: [] } ], memo
			);
			CliFixture.always(() -> {
				memo.servers.stop();
				CliFixture.removeDir(root);
			}, () -> body(server, memo.servers, oracles, root));
		});
	}

	/**
	 * Two configurations up and warm, their servers then holding every request that contains `text`, which only the second
	 * one's does and `act` makes: only the first one's server is left. The client sends its arguments a line each, `--display`
	 * and its request ahead of the build file.
	 */
	private static function secondHolds(
		text: String, act: (pool: OracleServerPool, oracles: Array<OracleConfig>, root: String) -> Void
	): Void {
		over([FIRST, SECOND], (server, pool, oracles, root) -> {
			pool.start(oracles);
			Assert.same([0, 0], statuses(pool, oracles), 'both servers came up and answer');
			server.mute(text);
			act(pool, oracles, root);
			onlyTheFirstServes(server, pool, oracles);
		});
	}

	/** The first of `oracles` is still compiled warm, and the second one's server held one request and was never asked again. */
	private static function onlyTheFirstServes(server: SilentServer, pool: OracleServerPool, oracles: Array<OracleConfig>): Void {
		Assert.same([0, null], statuses(pool, oracles), 'the first configuration keeps its server, the second has none');
		Assert.isTrue(pool.running(), 'the pool still serves');
		Assert.equals(1, server.held(), 'the mute server was waited for once');
		Assert.isFalse(server.letGo(), 'and not until it let go');
	}

	/** The status of each of `oracles` compiled through `pool`, null for one it has no answer for. */
	private static function statuses(pool: OracleServerPool, oracles: Array<OracleConfig>): Array<Null<Int>> {
		return [ for (run in pool.compile(oracles)) run?.status ];
	}

	/** `body` run with two processes at once. */
	private static function queued(body: () -> Void): Void {
		CliFixture.withEnv('APQ_ORACLE_PARALLEL', '2', body);
	}

	/** Starts `pool` and has its server answer the first compile. */
	private static function up(pool: OracleServerPool, oracles: Array<OracleConfig>): Void {
		pool.start(oracles);
		Assert.equals(0, pool.compile(oracles)[0]?.status, 'the server came up and answers');
	}

	/** A request went unanswered, and `pool` ended the server before that let its client go. */
	private static function abandoned(server: SilentServer, pool: OracleServerPool): Void {
		Assert.isTrue(server.held() > 0, 'the server held a request');
		Assert.isFalse(server.letGo(), 'the run moved on before the server let go');
		Assert.isFalse(pool.running(), 'and keeps no such server');
	}

	/** The verdict is the cold compile's: only it reads the tree. */
	private static function rejectedCold(oracles: Array<OracleConfig>): Void {
		Assert.isTrue(CompilerOracle.typecheckAll(oracles).match(Rejected(_)), 'the broken tree is rejected');
	}
	#end

}
