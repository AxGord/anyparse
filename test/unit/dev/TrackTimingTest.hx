package unit.dev;

import dev.TrackTiming;
import devkit.Branches;
import devkit.CpuMeter;
import sys.io.File;

/** `dev.TrackTiming`: the record a slot leaves for a track comes back whole, and the line over a run's records says what they add up to. */
@:nullSafety(Strict) final class TrackTimingTest extends Test {

	@:pin('control')
	@:killer('M-TRACKTIMING-KIND-ORDER')
	public function testTheLineSumsEachBuildKind(): Void {
		Assert.isNull(TrackTiming.line([], 4, 1000), 'no track was timed');
		Assert.equals(
			'timing: warm builds 2 (mean 15s), schema builds 1 (mean 0s), suite runs 3 (mean 4s), 2 answered killer-first,'
			+ ' resets (mean 1s), slots busy 100%',
			TrackTiming.line([
				ran(TrackTiming.SCHEMA, 0, 3, 'killers'),
				ran(TrackTiming.WARM, 10, 2, 'killers'),
				ran(TrackTiming.WARM, 20, 7, 'sliced')
			], 1, 45000)
		);
		Assert.equals(
			'timing: cold builds 1 (mean 30s), suite runs 0 (mean 0s), resets (mean 2s), slots busy 50%',
			TrackTiming.line([{ kind: TrackTiming.COLD, reset: 2000, build: 30000 }], 2, 32000), 'a build-only record'
		);
	}

	@:pin('control')
	@:killer('M-TRACKTIMING-RUN-NOT-HELD')
	public function testASlotIsBusyWhileATrackHoldsIt(): Void {
		Assert.stringContains(
			'slots busy 75%', TrackTiming.line([ran('schema', 0, 59, 'killers'), ran('schema', 0, 29, 'killers')], 2, 60000) ?? ''
		);
	}

	@:pin('control')
	@:killer('M-TRACKTIMING-UNMETERED-COUNTED')
	public function testTheCpuIsReadOverTheMeteredTracksOnly(): Void {
		final metered: TrackCost = {
			kind: 'schema',
			reset: 1000,
			build: 0,
			run: 9000,
			phase: 'killers',
			cpu: 8000
		};
		Assert.stringContains(', cpu 80% of a core a track', TrackTiming.line([metered, ran('schema', 0, 90, 'sliced')], 1, 101000) ?? '');
	}

	@:pin('control')
	@:killer('M-TRACKTIMING-ONE-FILE')
	public function testARecordComesBackWhole(): Void {
		TempDir.with(dir -> {
			final cost: TrackCost = {
				kind: 'narrow',
				reset: 1,
				build: 2,
				run: 3,
				phase: 'killers',
				cpu: 4
			};
			TrackTiming.save(dir.path, 'A', cost);
			Assert.same(cost, TrackTiming.read(dir.path, 'A'));
			Assert.isNull(TrackTiming.read(dir.path, 'B'), 'a track that ended before it was timed left none');
		});
	}

	@:pin('control')
	@:killer('M-TRACKTIMING-SERVER-CPU')
	public function testABuildInACompilerServerLeavesNoCpuReading(): Void {
		TempDir.with(dir -> {
			CpuMeter.begin(dir.file('usage'), Branches.TIME);
			final stamp: Null<CpuStamp> = CpuMeter.stamp();
			final served: Array<Null<Int>> = TrackTiming.SERVER_KINDS.map(kind -> TrackTiming.cpuOf(kind, stamp));
			final schema: Null<Int> = TrackTiming.cpuOf(TrackTiming.SCHEMA, stamp);
			CpuMeter.end();
			Assert.same([null, null], served, 'the server outlives the track');
			Assert.equals(0, schema, 'no process ran');
		});
	}

	@:pin('control')
	@:killer('M-TRACKTIMING-UNREADABLE-THROWS')
	public function testAnUnreadableRecordCostsOnlyItsOwnReading(): Void {
		TempDir.with(dir -> {
			File.saveContent(dir.file('Empty.timing'), '');
			File.saveContent(dir.file('Cut.timing'), '{"kind":"schema","reset":1');
			Assert.isNull(TrackTiming.read(dir.path, 'Empty'), 'a record its slot opened and never wrote');
			Assert.isNull(TrackTiming.read(dir.path, 'Cut'), 'a record its slot died in');
		});
	}

	/** A track reset in one second whose build and run took `build` and `run` seconds. */
	private static function ran(kind: String, build: Int, run: Int, phase: String): TrackCost {
		return {
			kind: kind,
			reset: 1000,
			build: build * 1000,
			run: run * 1000,
			phase: phase
		};
	}

}
