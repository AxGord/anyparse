package unit.dev;

import dev.BaseBranch;
import dev.BranchSign;
import dev.BranchWatch;
import dev.GateTree;
import devkit.Cmd.cmd;
import devkit.Summary.Outcome;
import haxe.Timer;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

/**
 * `dev.BaseBranch.read`: the time a row gives a base branch is the branch's own work, counted from the moment its pool lease
 * is granted (it rewrites its progress file then) and only its silence, under a ceiling on the wait for that grant.
 */
@:nullSafety(Strict) final class BaseBranchBudgetTest extends Test {

	private static inline final IDLE_MS: Int = 2000;
	private static inline final ROW: String = 'budget-row';

	/** A branch that waits for its lease longer than the row's budget and then settles inside it is read, not cut. */
	@:pin('control')
	@:killer('M-BASE-BRANCH-BUDGET-COUNTS-LEASE-WAIT')
	public function testALeaseWaitPastTheBudgetIsNotTheRowsWork(): Void {
		withAnnounced((branch, gate) -> {
			later('sleep 2.5 && ${grant(gate)} && sleep 0.5 && ${settle(gate, branch)}');
			Assert.equals('read', outcome(branch, gate));
		});
	}

	/** A branch whose own work, once granted, exceeds the budget is still no reading. */
	@:pin('control')
	@:killer('M-BASE-BRANCH-BUDGET-IGNORES-GRANT')
	public function testAGrantedBranchOverItsBudgetIsNotRead(): Void {
		withAnnounced((branch, gate) -> {
			later('sleep 0.2 && ${grant(gate)} && sleep 3.5 && ${settle(gate, branch)}');
			Assert.stringContains('made no progress', outcome(branch, gate));
		});
	}

	/** A branch never granted ends the wait at the ceiling: a dead pool does not hold the row for ever. */
	@:pin('control')
	@:killer('M-BASE-BRANCH-CEILING-LOOSE')
	public function testAnUngrantedBranchEndsTheWaitAtTheCeiling(): Void {
		withAnnounced((branch, gate) -> {
			later('sleep 4.6 && ${settle(gate, branch)}');
			Assert.stringContains('got no threads', outcome(branch, gate));
		});
	}

	/** An announcement forgets the progress an earlier run left, so a lease not yet granted is never taken for granted. */
	@:pin('control')
	@:killer('M-BASE-BRANCH-ANNOUNCE-KEEPS-OLD-GRANT')
	public function testAnAnnouncementForgetsAnEarlierRunsGrant(): Void {
		TempDir.with(dir -> {
			final gate: GateTree = gateOf(dir);
			final branch: BaseBranch = branchOf();
			FileSystem.createDirectory(Path.directory(gate.branchProgress(ROW)));
			File.saveContent(gate.branchProgress(ROW), ROW);
			branch.announce(gate);
			Assert.isFalse(FileSystem.exists(gate.branchProgress(ROW)));
		});
	}

	/**
	 * A branch whose one long command keeps moving its progress file is waited for past the row's limit and past the ceiling of a
	 * branch still queued: the limit measures silence, not length.
	 */
	@:pin('control')
	@:killer('M-BASE-BRANCH-BUDGET-MEASURES-LENGTH')
	public function testABranchThatKeepsMovingPastItsBudgetIsRead(): Void {
		withAnnounced((branch, gate) -> {
			File.saveContent(branch.pidFile(gate), '${js.Node.process.pid}');
			later('${grant(gate)} && for i in 1 2 3 4 5 6 7 8 9 10 11; do ${grant(gate)}; sleep 0.5; done; ${settle(gate, branch)}');
			Assert.equals('read', outcome(branch, gate));
		});
	}

	/**
	 * A branch that went silent leaves its why for the rows still to ask, naming the branch and where it stood: the next row is told
	 * at once and waits for nothing.
	 */
	@:pin('control')
	@:killer('M-BASE-BRANCH-CUT-LEAVES-NO-WHY')
	public function testASilentBranchLeavesItsWhyForTheNextRow(): Void {
		withAnnounced((branch, gate) -> {
			later(grant(gate));
			final told: String = outcome(branch, gate);
			final why: String = branch.unreadWhy(gate) ?? '';
			Assert.equals(why, told);
			Assert.stringContains('no progress for ${IDLE_MS / 1000} s', why);
			Assert.stringContains('last started: $ROW', why);
			final asked: Float = Timer.stamp();
			Assert.equals(why, outcome(branch, gate));
			Assert.isTrue(Timer.stamp() - asked < 1);
		});
	}

	/**
	 * A branch killed in its row lifts no announcement: the row that waits for it ends at once with the branch and the step it
	 * stood at, long before the silence would count.
	 */
	@:pin('control')
	@:killer('M-BASE-BRANCH-DEAD-WAITED-FOR')
	public function testAKilledBranchEndsTheWaitAtOnce(): Void {
		withAnnounced((branch, gate) -> {
			FileSystem.createDirectory(Path.directory(gate.branchProgress(ROW)));
			File.saveContent(gate.branchProgress(ROW), '$ROW: unit.Fake.testKilled');
			File.saveContent(branch.pidFile(gate), '${js.node.ChildProcess.spawnSync('true').pid}');
			final why: String = outcome(branch, gate);
			Assert.stringContains('the process of the branch $ROW ended without a result', why);
			Assert.stringContains('last started: $ROW: unit.Fake.testKilled', why);
		});
	}

	/** The branch leaves its own pid before it measures, and the next run's plan forgets it. */
	@:pin('control')
	@:killer('M-BASE-BRANCH-LEAVES-NO-PID')
	public function testABranchLeavesItsPidUntilTheNextRun(): Void {
		TempDir.with(dir -> {
			final gate: GateTree = gateOf(dir);
			final branch: BaseBranch = branchOf();
			branch.announce(gate);
			var left: String = '';
			Assert.equals(
				Passed, branch.settle(gate, () -> {
					if (FileSystem.exists(branch.pidFile(gate))) left = File.getContent(branch.pidFile(gate));
					return null;
				})
			);
			Assert.equals('${js.Node.process.pid}', left);
			branch.reset(gate);
			Assert.isFalse(FileSystem.exists(branch.pidFile(gate)));
		});
	}

	/** A row that waits for a branch that moves is no silent row: its own branch's progress file says what it waits for. */
	@:pin('control')
	@:killer('M-BASE-BRANCH-WAITER-SILENT')
	public function testAWaitingRowShowsItsOwnWatchThatItWaits(): Void {
		withAnnounced((branch, gate) -> {
			final progress: String = gate.log('waiter.progress');
			gate.options.sign = new BranchSign(progress, 'suite');
			later('${grant(gate)} && sleep 0.5 && ${settle(gate, branch)}');
			Assert.equals('read', outcome(branch, gate));
			Assert.isTrue(FileSystem.exists(progress));
			Assert.equals('suite: waits for the branch $ROW', File.getContent(progress));
		});
	}

	/** A branch cut between leaving its own why and lifting its announcement is over with that why, not with the cut. */
	@:pin('control')
	@:killer('M-BASE-BRANCH-CUT-HIDES-ITS-WHY')
	public function testABranchCutAfterItLeftItsWhyKeepsIt(): Void {
		withAnnounced((branch, gate) -> {
			later('${grant(gate)} && sleep 0.5 && printf "no build" > ${gate.log(branch.unreadFile)}');
			Assert.equals('no build', outcome(branch, gate));
		});
	}

	private static function outcome(branch: BaseBranch, gate: GateTree): String {
		return switch branch.read(gate, () -> FileSystem.exists(gate.log('reading')) ? 'x' : null, () -> 'measured', 'over the budget') {
			case Got(_): 'read';
			case NotGot(why): why;
		};
	}

	private static function branchOf(): BaseBranch {
		return new BaseBranch(ROW, 'budget.pending', 'budget.unread', 'BASE_BRANCH_BUDGET_CACHE', 'base-branch-budget');
	}

	/** The command of a branch granted its lease: the progress file the branch process rewrites as it starts its row. */
	private static function grant(gate: GateTree): String {
		return 'mkdir -p ${Path.directory(gate.branchProgress(ROW))} && printf $ROW > ${gate.branchProgress(ROW)}';
	}

	/** The command of a branch that leaves its reading and lifts its announcement. */
	private static function settle(gate: GateTree, branch: BaseBranch): String {
		return 'printf x > ${gate.log('reading')} && rm ${gate.log(branch.pendingFile)}';
	}

	private static function gateOf(dir: TempDir): GateTree {
		final tree: String = dir.file('tree');
		final logs: String = dir.file('logs');
		FileSystem.createDirectory(tree);
		FileSystem.createDirectory(logs);
		File.saveContent(Path.join([tree, 'keep']), tree);
		cmd('git init -q -b main').at(tree).check();
		cmd('git add -A').at(tree).check();
		cmd('git -c user.name=t -c user.email=t@t commit -q -m base').at(tree).check();
		return new GateTree({
			tree: tree,
			logs: logs,
			baseline: false,
			frozen: [],
			infra: [],
			arms: [],
			allow: [],
			allowArms: [],
			noArms: false,
			threads: null,
			run: 'r'
		});
	}

	/** `body` with every row limit set to `IDLE_MS`; the environment is restored afterwards, even when `body` throws. */
	private static function withBudget(body: () -> Void): Void {
		final saved: Null<String> = Sys.getEnv(BranchWatch.IDLE_VAR);
		CliFixture.always(() -> {
			if (saved == null)
				js.Syntax.code('delete process.env[{0}]', BranchWatch.IDLE_VAR)
			else
				Sys.putEnv(BranchWatch.IDLE_VAR, saved);
		}, () -> {
			Sys.putEnv(BranchWatch.IDLE_VAR, '$IDLE_MS');
			body();
		});
	}

	/** `command` started in the background, to end after the test's own wait has begun: what another process does to the gate's logs. */
	private static function later(command: String): Void {
		js.Syntax.code("require('child_process').exec({0})", command);
	}

	/** `body` under the test's budget, with a branch already announced in a gate of its own. */
	private static function withAnnounced(body: (branch: BaseBranch, gate: GateTree) -> Void): Void {
		TempDir.with(dir -> withBudget(() -> {
			final gate: GateTree = gateOf(dir);
			final branch: BaseBranch = branchOf();
			branch.announce(gate);
			body(branch, gate);
		}));
	}

}
