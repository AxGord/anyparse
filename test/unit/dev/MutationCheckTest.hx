package unit.dev;

import dev.GateTree;
import dev.MutationCheck;
import dev.MutationSlot;
import dev.SliceGate;
import devkit.Result;
import sys.io.File;
import unit.cli.CliFixture;

/**
 * `dev mutation-check`'s own half: the manifest it reads (every refusal before a slot is made), the default job count,
 * the report row and the timing line. A track's work is `MutationSlotTest`'s.
 */
@:nullSafety(Strict) final class MutationCheckTest extends Test {

	public function testAManifestLineIsFourFieldsTheLastKeepingItsBars(): Void {
		final rows: Array<TrackRow> =
			parsed('# a comment\n\n  A-1 | p.patch | unit.X | unit.X.testA,unit.X.test|B  \nB | /abs.patch | ALL |\n');
		Assert.equals(2, rows.length);
		Assert.same({
			name: 'A-1',
			patch: '/m/p.patch',
			filter: 'unit.X',
			expected: 'unit.X.testA,unit.X.test|B',
			killers: 'unit.X.testA,unit.X.test|B'
		}, rows[0], 'a declared arm runs its expected failures first');
		Assert.same({
			name: 'B',
			patch: '/abs.patch',
			filter: 'ALL',
			expected: '',
			killers: ''
		}, rows[1], 'an absolute patch path passes through');
	}

	public function testAMalformedLineIsRefusedByItsNumber(): Void {
		Assert.equals('m:2: expected 4 \'|\'-separated fields', refusal('\nA | p | f\n'));
		Assert.equals('m:1: bad track name \'a b\' (allowed: A-Za-z0-9_.-)', refusal('a b | p | f | e\n'));
		Assert.equals('m:1: track \'A\' has no patch file', refusal('A |  | f | e\n'));
		Assert.equals('m:1: track \'A\' has an empty APQ_TEST filter (use ALL for the whole suite)', refusal('A | p |  | e\n'));
	}

	public function testTheDefaultJobsAreBoundByMemoryAndSpareTwoCores(): Void {
		final gib: Float = 1024 * 1024 * 1024;
		Assert.equals(12, MutationCheck.defaultJobs(16, 64 * gib));
		Assert.equals(6, MutationCheck.defaultJobs(16, 32 * gib + 1), 'memory binds: five GiB a job');
		Assert.equals(1, MutationCheck.defaultJobs(2, 64 * gib), 'never fewer than one');
		Assert.equals(1, MutationCheck.defaultJobs(8, 4 * gib));
	}

	public function testARefusedManifestRunsNothing(): Void {
		TempDir.with(dir -> {
			final manifest: String = dir.file('manifest');
			Assert.equals(2, run(dir.file('nothing')), 'no manifest');
			File.saveContent(manifest, '# only a comment\n');
			Assert.equals(2, run(manifest), 'no tracks');
			File.saveContent(dir.file('p.patch'), '');
			File.saveContent(manifest, 'A | p.patch | ALL |\nA | p.patch | ALL |\n');
			Assert.equals(2, run(manifest), 'a duplicate name');
			File.saveContent(manifest, 'A | missing.patch | ALL |\n');
			Assert.equals(2, run(manifest), 'a missing patch');
			File.saveContent(manifest, 'A | p.patch | ALL |\n');
			for (jobs in ['0', '00', '-1', 'two']) Assert.equals(2, run(manifest, jobs), '--jobs $jobs');
		});
	}

	public function testAReportRowPadsItsColumns(): Void {
		Assert.equals(
			'KILLED     M-X                  filter=unit.A         1 tests failed',
			MutationCheck.reportRow('KILLED', 'M-X', 'unit.A', '1 tests failed')
		);
		Assert.equals(
			'SURVIVED   M-A-VERY-LONG-ARM-NAME filter=unit.SomeLongClassTest d',
			MutationCheck.reportRow('SURVIVED', 'M-A-VERY-LONG-ARM-NAME', 'unit.SomeLongClassTest', 'd'),
			'a column wider than its pad is never cut'
		);
	}

	public function testTheTimingLineSumsEachBuildKind(): Void {
		Assert.isNull(MutationCheck.timingLine([]));
		Assert.equals(
			'timing: warm builds 2 (mean 15s), schema builds 1 (mean 0s), suite runs 3 (mean 4s), 2 answered killer-first',
			MutationCheck.timingLine(['schema 0 3 killers\n', 'warm 10 2 killers\n', 'warm 20 7 sliced\n'])
		);
		Assert.equals(
			'timing: cold builds 1 (mean 30s), suite runs 0 (mean 0s)', MutationCheck.timingLine(['cold 30\n']), 'a build-only record'
		);
	}

	public function testALeaseBoundsTheDefaultJobsAndAnExplicitAsk(): Void {
		final gib: Float = 1024 * 1024 * 1024;
		Assert.equals(4, MutationCheck.defaultJobs(16, 64 * gib, 4), 'a lease replaces the cores');
		Assert.equals(2, MutationCheck.defaultJobs(16, 12 * gib, 4), 'memory still binds under a lease');
		Assert.equals(1, MutationCheck.defaultJobs(16, 64 * gib, 1));
		Assert.same(Count(12, null), MutationCheck.jobsFor(null, null, 16, 64 * gib), 'no lease, no ask: the machine default');
		Assert.same(Count(4, null), MutationCheck.jobsFor(null, 4, 16, 64 * gib), 'no ask under a lease: the lease');
		Assert.same(Count(3, null), MutationCheck.jobsFor('3', 4, 16, 64 * gib), 'an ask within the lease stands');
		Assert.same(Count(4, '--jobs 12 exceeds the pool lease of 4 thread(s): running 4'), MutationCheck.jobsFor('12', 4, 16, 64 * gib));
		Assert.same(Count(12, null), MutationCheck.jobsFor('12', null, 16, 64 * gib), 'outside a lease the ask is not clamped');
	}

	public function testAJobsAskThatIsNoPositiveIntegerIsRefusedWhateverTheLease(): Void {
		for (asked in ['0', '00', '-1', 'two']) for (held in [null, 4])
			Assert.same(Unusable('--jobs must be a positive integer, got \'$asked\''), MutationCheck.jobsFor(asked, held, 16, 1e12));
	}

	/**
	 * The slot processes of a mutation run see no corpus fork, whatever the caller's shell holds, and the caller keeps its own
	 * value: a verdict does not depend on the shell it was started from.
	 */
	@:pin('control')
	@:killer('M-CHECK-SLOT-KEEPS-FORK')
	public function testASlotProcessSeesNoCorpusForkAndTheCallerKeepsIt(): Void {
		TempDir.with(dir -> {
			final script: String = dir.file('slot.js');
			File.saveContent(script, 'process.stdout.write("[" + (process.env.${GateTree.FORK_VAR} ?? "unset") + "]");');
			final fork: String = GateTree.FORK_VAR;
			final before: String = Sys.getEnv(fork) ?? '';
			CliFixture.always(() -> Sys.putEnv(fork, before), () -> {
				Sys.putEnv(fork, '/a/fork');
				final seen: Result = MutationCheck.slotCommand(script, 1, dir.file('work')).run();
				Assert.isTrue(seen.out == '[]' || seen.out == '[unset]', 'the slot saw ${seen.out}');
				Assert.equals('/a/fork', Sys.getEnv(fork));
			});
		});
	}

	/**
	 * The arms phase asks for a range up to `SliceGate.ARMS_THREADS`, so the kill run's slots follow the lease the pool granted,
	 * never the top of the range: a grant below it runs that many, and the top asked outright is clamped to it.
	 */
	public function testTheKillRunsJobsFollowTheGrantedLeaseNotTheTopOfTheRange(): Void {
		final gib: Float = 1024 * 1024 * 1024;
		for (granted in 1...SliceGate.ARMS_THREADS + 1) {
			Assert.same(Count(granted, null), MutationCheck.jobsFor(null, granted, 16, 64 * gib), 'no ask under a grant of $granted');
			final top: String = '${SliceGate.ARMS_THREADS}';
			final expected: JobCount = granted == SliceGate.ARMS_THREADS
				? Count(granted, null)
				: Count(granted, '--jobs $top exceeds the pool lease of $granted thread(s): running $granted');
			Assert.same(expected, MutationCheck.jobsFor(top, granted, 16, 64 * gib), 'the top asked under a grant of $granted');
		}
	}

	/** A hung track is a kill: it counts among the killed, the tally names it apart, and the run's status stays 0. */
	@:pin('control')
	@:killer('M-CHECK-TALLY-HUNG-IS-A-KILL')
	public function testAHungTrackCountsAsKilledIsNamedApartAndFailsNothing(): Void {
		final total: VerdictTally = MutationCheck.tally(['KILLED', MutationSlot.HUNG], false);
		Assert.equals('2 tracks: 2 killed, 0 survived, 0 mismatch, 0 error, 1 of the killed hung', total.line);
		Assert.equals(0, total.status);
		Assert.equals(
			'1 tracks: 1 killed, 0 survived, 0 mismatch, 0 error', MutationCheck.tally(['KILLED'], false).line, 'no hang, no clause'
		);
	}

	@:pin('control')
	@:killer('M-MUTCHECK-REACH-MARK-EXPECTED')
	public function testAReachMarkedLineExpectsNoFailureByNameAndRunsItsReachedTestsFirst(): Void {
		final rows: Array<TrackRow> = parsed('auto.1 | p.patch | unit.X,unit.Y | reach: unit.X.testA,unit.Y.testB\n');
		Assert.same({
			name: 'auto.1',
			patch: '/m/p.patch',
			filter: 'unit.X,unit.Y',
			expected: '',
			killers: 'unit.X.testA,unit.Y.testB'
		}, rows[0]);
	}

	private static function parsed(text: String): Array<TrackRow> {
		return switch MutationCheck.parseManifest(text, 'm', '/m') {
			case Rows(rows): rows;
			case Refused(why): throw why;
		};
	}

	private static function refusal(text: String): String {
		return switch MutationCheck.parseManifest(text, 'm', '/m') {
			case Rows(_): 'accepted';
			case Refused(why): why;
		};
	}

	private static function run(manifest: String, ?jobs: String): Int {
		return MutationCheck.run({
			repo: '/nonexistent',
			manifest: manifest,
			jobs: jobs,
			keep: false,
			buildOnly: false,
			killerFirst: false,
			schema: null,
			base: 'HEAD'
		});
	}

}
