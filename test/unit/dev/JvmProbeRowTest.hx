package unit.dev;

import dev.JvmProbeRow;
import dev.LessonsFile.Lesson;
import devkit.Result;
import devkit.Summary;
import sys.io.File;

using Lambda;
using StringTools;

/**
 * `dev.JvmProbeRow`: a slice gate and a quick battery compile the static-target probe and run nothing of it; a full battery
 * runs it too, and a red run of a land is held by one open queue line instead of refusing the land.
 */
@:nullSafety(Strict) final class JvmProbeRowTest extends Test {

	private static final GREEN: String = 'gate: files=2 wrote=2 threw=0 lintdiff=1+0-\n';
	private static final THREW: String = 'gate: files=2 wrote=2 threw=1 lintdiff=1+0-\n';
	private static final BUILD: String = 'haxe tools/jvm-portability.hxml';
	private static final RUN: String = 'java -jar bin/jvm-portability.jar';

	@:pin('control')
	@:killer('M-JVM-ROW-COMPILE-RUNS-PROBE')
	public function testTheCompileAloneNeverRunsTheProbe(): Void {
		final ran: Array<String> = [];
		final notes: Array<String> = [];
		Assert.isTrue(JvmProbeRow.compiled('/tree', probe(ran, true, THREW), notes.push).match(Passed));
		Assert.same([BUILD], ran);
		Assert.same(['compiled for --jvm; the round trip and the lint run in a full battery'], notes, 'the row says what it left out');
	}

	@:pin('control')
	@:killer('M-JVM-ROW-RED-COMPILE-PASSES')
	public function testACoreThatNoLongerCompilesFailsTheRow(): Void {
		final ran: Array<String> = [];
		switch JvmProbeRow.compiled('/tree', probe(ran, false, GREEN), _ -> {}) {
			case Failed(why):
				Assert.stringContains('no longer compiles for --jvm', why);
				Assert.stringContains('Core.hx:1: error', why);
			case other:
				Assert.fail('expected a failed row, got $other');
		}
		Assert.isTrue(JvmProbeRow.full('/tree', probe(ran, false, GREEN), filing('/none', []), _ -> {}).match(Failed(_)));
		Assert.same([BUILD, BUILD], ran, 'a full battery files no line for a compile the slice itself broke, and runs nothing');
	}

	public function testAFullBatteryCompilesThenRunsTheProbe(): Void {
		final ran: Array<String> = [];
		final notes: Array<String> = [];
		Assert.isTrue(JvmProbeRow.full('/tree', probe(ran, true, GREEN), null, notes.push).match(Passed));
		Assert.same([BUILD, RUN], ran);
		Assert.same(['compiled for --jvm, every file written back, nothing threw'], notes);
	}

	public function testARedProbeOfABatteryNoLandRunsFailsIt(): Void {
		Assert.isTrue(JvmProbeRow.full('/tree', probe([], true, THREW), null, _ -> {}).match(Failed(_)));
	}

	@:pin('control')
	@:killer('M-JVM-ROW-RED-NOT-FILED')
	public function testARedProbeOfALandIsFiledAndTheLandGoesOn(): Void {
		final lines: Array<Lesson> = [];
		final notes: Array<String> = [];
		Assert.isTrue(JvmProbeRow.full('/tree', probe([], true, THREW), filing('/none', lines), notes.push).match(Passed));
		Assert.same(['JVM-PROBE-RED-AB12CD34'], lines.map(line -> line.id));
		Assert.stringContains('threw', lines[0].text);
		Assert.same(1, notes.length);
		Assert.isTrue(notes[0].startsWith('RED, filed as JVM-PROBE-RED-AB12CD34'), notes[0]);
	}

	@:pin('control')
	@:killer('M-JVM-ROW-FILED-TWICE')
	public function testARedProbeAnOpenLineHoldsIsNotFiledAgain(): Void {
		TempDir.with(dir -> {
			final queue: String = dir.file('queue.yaml');
			final lines: Array<Lesson> = [];
			final notes: Array<String> = [];
			File.saveContent(queue, 'tasks:\n  - id: JVM-PROBE-RED-OLD\n    status: pending\n');
			Assert.isTrue(JvmProbeRow.full('/tree', probe([], true, THREW), filing(queue, lines), notes.push).match(Passed));
			Assert.same([], lines.map(line -> line.id));
			Assert.isTrue(notes[0].startsWith('RED, already filed as JVM-PROBE-RED-OLD: '), notes.join('\n'));
			File.saveContent(
				queue, 'tasks:\n  - id: JVM-PROBE-RED-OLD\n    status: done\n    ended: 2026-12-01\n  - id: OTHER\n    status: pending\n'
			);
			Assert.isTrue(JvmProbeRow.full('/tree', probe([], true, THREW), filing(queue, lines), _ -> {}).match(Passed));
			Assert.same(['JVM-PROBE-RED-AB12CD34'], lines.map(line -> line.id), 'neither an ended line nor another open one holds it');
		});
	}

	@:pin('control')
	@:killer('M-JVM-ROW-REFUSED-FILING-PASSES')
	public function testARedProbeTheQueueRefusesFailsTheRow(): Void {
		switch JvmProbeRow.full('/tree', probe([], true, THREW), { queue: '/none', sink: _ -> 'no lock', head: 'ab12cd34' }, _ -> {}) {
			case Failed(why):
				Assert.stringContains('not filed: no lock', why);
			case other:
				Assert.fail('expected a failed row, got $other');
		}
	}

	/** The slice gate's row keeps the transcript of its compile in the log, and shows the errors of a red one under the table. */
	@:pin('control')
	@:killer('M-JVM-ROW-GATE-TRANSCRIPT-LOST')
	public function testTheGateRowKeepsItsTranscriptAndShowsARedCompile(): Void {
		TempDir.with(dir -> {
			final log: String = dir.file('jvm.log');
			final green: Summary = new Summary();
			Assert.isTrue(green.time('jvm', () -> JvmProbeRow.gated(true, '/tree', probe([], true, GREEN), green, log)).match(Passed));
			Assert.stringContains('Core.hx:2: Warning', File.getContent(log));
			Assert.same([], green.steps()[0].excerpt, 'a green compile shows none of its warnings');
			final red: Summary = new Summary();
			final failed: Outcome = red.time('jvm', () -> JvmProbeRow.gated(true, '/tree', probe([], false, GREEN), red, log));
			Assert.isTrue(failed.match(Failed(_)));
			Assert.stringContains('Core.hx:1: error', File.getContent(log));
			Assert.stringContains('Core.hx:1: error', red.steps()[0].excerpt.join('\n'));
		});
	}

	public function testASliceThatMovedNoJvmInputCompilesNothing(): Void {
		final ran: Array<String> = [];
		final outcome: Outcome = JvmProbeRow.gated(false, '/tree', probe(ran, true, GREEN), new Summary(), '/none/jvm.log');
		Assert.isTrue(outcome.match(Skipped(_)));
		Assert.same([], ran);
	}

	/**
	 * A battery skips the compile only when no jvm input moved since its base, and says so. The whole probe runs whatever moved:
	 * the landings before this one only compiled it.
	 */
	@:pin('control')
	@:killer('M-JVM-ROW-WHOLE-SKIPPED-UNMOVED')
	public function testOnlyTheCompileIsSkippedOnAnUntouchedCore(): Void {
		final unmoved: String = 'neither src/ nor the probe moved since b1';
		Assert.equals(unmoved, skipped(false, false, ['git diff' => 'docs/notes.md\n']));
		Assert.isNull(skipped(false, false, ['git diff' => 'docs/notes.md\ntools/jvm-portability.hxml\n']), 'the probe build file moved');
		Assert.isNull(skipped(false, false, ['git diff' => null]), 'a diff git cannot read hides nothing');
		Assert.equals('no baseline commit to diff the core against', skipped(false, false, ['git cat-file' => null]));
		Assert.equals(
			'no baseline commit to diff the core against', JvmProbeRow.skip('/repo', null, false, false, probe([], true, '')), 'a first run'
		);
		Assert.isNull(skipped(true, false, ['git diff' => 'docs/notes.md\n']), 'the whole probe');
		Assert.equals('java is absent', skipped(true, false, ['java -version' => null]));
		Assert.equals('--no-jvm', skipped(true, true, []));
	}

	private static function filing(queue: String, lines: Array<Lesson>): RedFiling {
		return {
			queue: queue,
			sink: lesson -> {
				lines.push(lesson);
				return null;
			},
			head: 'ab12cd34'
		};
	}

	/** A probe whose build ends `builds` and whose run prints `report`, each command recorded in `ran`. */
	private static function probe(ran: Array<String>, builds: Bool, report: String): ProbeRun {
		return command -> {
			final line: String = command.argv.join(' ');
			ran.push(line);
			final build: Bool = line == BUILD;
			return new Result(line, {
				status: build && !builds ? 1 : 0,
				out: build ? '' : report,
				err: if (!build)
					''
				else if (builds)
					'src/Core.hx:2: Warning : this error type is deprecated\n'
				else
					'src/Core.hx:1: error : js.node\n',
				failure: '',
				overflowed: false
			});
		};
	}

	/**
	 * Why a battery over the base `b1` skips the probe, each command answered with the output `answers` gives the key it holds
	 * every word of, null for a failed run; a command no key names succeeds and prints nothing.
	 */
	private static function skipped(whole: Bool, off: Bool, answers: Map<String, Null<String>>): Null<String> {
		return JvmProbeRow.skip('/repo', 'b1', whole, off, command -> {
			var out: Null<String> = '';
			for (key => answer in answers) if (key.split(' ').foreach(word -> command.argv.contains(word))) out = answer;
			return new Result(command.argv.join(' '), {
				status: out == null ? 1 : 0,
				out: out ?? '',
				err: '',
				failure: '',
				overflowed: false
			});
		});
	}

}
