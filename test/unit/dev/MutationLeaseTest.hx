package unit.dev;

import dev.BranchWatch;
import dev.GateMemory;
import dev.MutationLease;
import dev.SliceGate;
import devkit.Command;
import devkit.Lease.LeaseMode;
import unit.devkit.DeclaredMemory;

/** `dev.MutationLease`: what each heavy process of a generated-mutants run asks the pool for, and which gate's row asks so. */
@:nullSafety(Strict) final class MutationLeaseTest extends Test {

	/** The machine of a cloud session, in MiB. */
	private static inline final CLOUD_MIB: Int = 15 * 1024;

	/** The `wf-run` no test here starts. */
	private static final WF_RUN: String = '/p/scripts/wf-run';

	/** The branches of a whole-suite gate whose base suite is not yet read: three heavy ones. */
	private static final HEAVY: Array<Array<String>> = [['suite', 'corpus'], [SliceGate.AUTO_ROW], ['base'], ['lint'], ['infra4']];

	/** Each process leases the threads whose part of the memory holds it, and one where nothing bounds the memory. */
	@:pin('control')
	@:killer('M-MUTLEASE-BUILD-MEMORY-DROPPED', 'M-MUTLEASE-PROCESS-MEMORY-DROPPED', 'M-MUTLEASE-TREE-UNNAMED')
	@:killer('M-GATE-SUITE-MEMORY-BELOW-PEAK')
	public function testEachProcessLeasesTheThreadsThatHoldIt(): Void {
		final asked: Int -> Array<String> = mib -> DeclaredMemory.with(mib, () -> {
			final lease: MutationLease = new MutationLease(Own(WF_RUN, 4), '/w/tree/');
			[lease.build, lease.shard, lease.slot].map(phase -> threadsAndLabel(phase(Command.of(['node']))));
		});
		Assert.same([
			'2 mutation-auto tree build',
			'2 mutation-auto tree reach',
			'2 mutation-auto tree runs'
		], asked(CLOUD_MIB));
		Assert.same([
			'1 mutation-auto tree build',
			'1 mutation-auto tree reach',
			'1 mutation-auto tree runs'
		], asked(0));
	}

	/**
	 * A run that leases by itself fans out to what the whole pool holds at once, never past the knee of either phase, and deals its
	 * reach over more shards than run at once.
	 */
	@:pin('control')
	@:killer('M-MUTLEASE-KNEE-DROPPED', 'M-MUTLEASE-ONE-PIECE')
	public function testARunFansOutToWhatThePoolHolds(): Void {
		final fanned: (Int, Int) -> String = (mib, budget) -> DeclaredMemory.with(mib, () -> {
			final lease: MutationLease = new MutationLease(Own(WF_RUN, budget), 'tree');
			'${lease.reaching()} ${lease.shards()} ${lease.jobs()} ${lease.unleased(8)}';
		});
		Assert.equals('2 4 2 1', fanned(CLOUD_MIB, 4));
		Assert.equals('4 8 4 1', fanned(0, 4));
		Assert.equals('4 8 6 1', fanned(0, 18));
		Assert.equals('1 2 1 1', fanned(CLOUD_MIB, 1));
	}

	/** Inside a lease the caller holds, and without a pool, no command asks for one: the run shares what it was given. */
	@:pin('control')
	@:killer('M-MUTLEASE-HELD-SHARDS')
	public function testARunInsideALeaseAsksForNone(): Void {
		final command: Command = Command.of(['node', 'x']);
		for (mode in [Held(3), Unpooled]) {
			final lease: MutationLease = new MutationLease(mode, 'tree');
			for (phase in [lease.build, lease.shard, lease.slot]) Assert.same(['node', 'x'], phase(command).argv, '$mode');
			Assert.isNull(lease.jobs(), '$mode');
		}
		final held: MutationLease = new MutationLease(Held(3), 'tree');
		Assert.same([3, 3, 3], [held.reaching(), held.shards(), held.unleased(8)]);
		Assert.equals(8, new MutationLease(Unpooled, 'tree').unleased(8));
	}

	/**
	 * Only a pool too small to hold the row's shards in its share starts the row unleased: on a workstation's pool the row keeps
	 * its one lease and waits in the queue once, and inside a held lease it asks for nothing.
	 */
	@:pin('control')
	@:killer('M-MUTLEASE-BY-PHASE-EVERYWHERE', 'M-MUTLEASE-ROW-ONE-SHARE')
	public function testOnlyASmallPoolLeasesTheRowByPhase(): Void {
		final alone: (Int, LeaseMode, String) -> Bool = (mib, mode, row) ->
			DeclaredMemory.with(mib, () -> GateMemory.leasesItself(mode, HEAVY, demand, [row]));
		Assert.isTrue(alone(CLOUD_MIB, Own(WF_RUN, 4), SliceGate.AUTO_ROW));
		Assert.isTrue(alone(0, Own(WF_RUN, 4), SliceGate.AUTO_ROW));
		Assert.isTrue(alone(0, Own(WF_RUN, 11), SliceGate.AUTO_ROW));
		Assert.isFalse(alone(0, Own(WF_RUN, 12), SliceGate.AUTO_ROW));
		Assert.isFalse(alone(0, Own(WF_RUN, 18), SliceGate.AUTO_ROW));
		Assert.isFalse(alone(CLOUD_MIB, Held(4), SliceGate.AUTO_ROW));
		Assert.isFalse(alone(CLOUD_MIB, Unpooled, SliceGate.AUTO_ROW));
		Assert.isFalse(alone(CLOUD_MIB, Own(WF_RUN, 4), 'suite'));
		Assert.isTrue(alone(0, Own(WF_RUN, 18), 'infra4'));
	}

	/** A branch that takes its leases itself waits for the pool with no sign of life, so it is given the time of a whole branch run. */
	@:pin('control')
	@:killer('M-BRANCH-WATCH-OWN-LEASE-WAIT')
	@:access(devkit.Command)
	public function testABranchThatLeasesItselfMayWaitForThePool(): Void {
		final row: Array<String> = [SliceGate.AUTO_ROW];
		Assert.equals(2 * BranchWatch.idleOf(row), BranchWatch.idleOf(row, true));
		final limits: Bool -> Int = alone -> BranchWatch.watchBranch(Command.of(['node']), row, '/p/progress', alone)._guard.idle;
		Assert.equals(BranchWatch.idleOf(row, true), limits(true));
		Assert.equals(BranchWatch.idleOf(row), limits(false));
	}

	/** The gate gives a `mutation-auto` branch it starts unleased the time to wait for the pool, and one it leases the limit of its row. */
	@:pin('control')
	@:killer('M-GATE-OWN-LEASE-WAIT-UNPASSED')
	@:access(devkit.Command)
	@:access(dev.SliceGate)
	@:access(unit.dev.SliceGateTest)
	public function testTheGateLetsARowThatLeasesByPhaseWaitForThePool(): Void {
		TempDir.with(dir -> {
			final tree: String = SliceGateTest.scratchTree(dir, SliceGateTest.BASE_REGISTRY, SliceGateTest.GRAPH_HXQ);
			final row: Array<String> = [SliceGate.AUTO_ROW];
			final limit: Int -> Int = budget -> {
				final mode: LeaseMode = Own(WF_RUN, budget);
				final gate: SliceGate = new SliceGate({
					tree: tree,
					logs: '$tree-logs',
					baseline: false,
					frozen: [],
					infra: [],
					arms: [],
					allow: [],
					allowArms: [],
					noArms: false,
					threads: null,
					run: 'r'
				}, mode);
				gate.branchCommand('self.js', null, rows -> GateMemory.leasesItself(mode, HEAVY, demand, rows))(row)._guard.idle;
			};
			DeclaredMemory.with(CLOUD_MIB, () -> Assert.equals(BranchWatch.idleOf(row, true), limit(4)));
			DeclaredMemory.with(0, () -> Assert.equals(BranchWatch.idleOf(row), limit(18)));
		});
	}

	/** Processes on leases of their own hold what they ran, however many the pool could hold; those of one lease hold it throughout. */
	@:pin('control')
	@:killer('M-MUTLEASE-HELD-WHOLE-FAN-OUT')
	public function testAStepHoldsWhatItsLeasedProcessesRan(): Void {
		final held: LeaseMode -> Float = mode -> new MutationLease(mode, 'tree').held(10, 4, 12);
		Assert.equals(12.0, held(Own(WF_RUN, 4)));
		Assert.equals(40.0, held(Held(4)));
		Assert.equals(40.0, held(Unpooled));
	}

	/** The threads a gate's branch holds: none of its own for a heavy one. */
	private static function demand(rows: Array<String>): Null<Int> {
		return SliceGate.demandOf({
			recording: false,
			infra: 0,
			touchedHx: true,
			jvmMoved: false,
			kitsMoved: false,
			typerMoved: false,
			ruleInfra: null
		}, rows);
	}

	/** The `--threads` value and the label the leased `command` asks with. */
	private static function threadsAndLabel(command: Command): String {
		final argv: Array<String> = command.argv;
		return '${argv[argv.indexOf('--threads') + 1]} ${argv[argv.indexOf('--label') + 1]}';
	}

}
