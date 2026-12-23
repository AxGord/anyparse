package dev;

import dev.JvmProbe.ProbeCommands;
import dev.LandProbeFold.QueueSink;
import dev.LessonsFile.Lesson;
import dev.QueueFile.QueueLine;
import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Excerpt;
import devkit.Result;
import devkit.Summary;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/** Runs one command of the probe, keeping its transcript where the caller's rows keep theirs. */
typedef ProbeRun = (command: Command) -> Result;

/** Where a red full probe is filed: the queue document, what adds a line to it, and the commit the probe ran over. */
typedef RedFiling = { final queue: String; final sink: QueueSink; final head: String; }

/**
 * The one answer to "which part of the static-target probe a gate runs, and what becomes of a red one": a slice gate and a
 * quick battery run its compile alone, which refuses the slice; a full battery also runs the round trip and the lint, whose
 * red is filed as a queue line, since any landing after the last full battery may have brought it.
 */
@:nullSafety(Strict) final class JvmProbeRow {

	private static final ID_PREFIX: String = 'JVM-PROBE-RED-';

	/** The compile of the core for `--jvm` in `tree`, its verdict a line to `note`. */
	public static function compiled(tree: String, run: ProbeRun, note: String -> Void): Outcome {
		final build: Result = run(commands().build.at(tree));
		if (!build.ok) return Failed('the core no longer compiles for --jvm: ${GateTree.quote(build)}');
		note('compiled for --jvm; the round trip and the lint run in a full battery');
		return Passed;
	}

	/**
	 * The compile, then the round trip and the lint. A red run with a `filing` passes once an open queue line holds it, and
	 * fails when none could be added; with no `filing` (a battery no land runs) it fails.
	 */
	public static function full(tree: String, run: ProbeRun, filing: Null<RedFiling>, note: String -> Void): Outcome {
		final built: Outcome = compiled(tree, run, _ -> {});
		if (!built.match(Passed)) return built;
		final why: Null<String> = JvmProbe.refusal(run(commands().run.at(tree)));
		if (why != null) return filing == null ? Failed(why) : filed(why, filing, note);
		note('compiled for --jvm, every file written back, nothing threw');
		return Passed;
	}

	/** The queue line of the red probe `why` over the commit `head`. */
	public static function lessonOf(why: String, head: String): Lesson {
		return {
			slice: head,
			id: ID_PREFIX + head.toUpperCase(),
			kind: LessonsFile.REPRODUCED,
			touches: ['tools/src/dev/JvmPortability.hx'],
			repro: 'node bin/dev.js jvm-portability',
			text: 'The full static-target probe of the battery of $head is red: $why. The gates only compile the probe, so any '
				+ 'landing since the last full battery may have brought it. Fix the core, not the probe, and set `touches` to '
				+ 'the files of the cause (docs/testing.md § "The core stays target-independent").'
		};
	}

	/** `run`, the whole transcript of each command handed to `keep`. */
	public static function keeping(run: ProbeRun, keep: String -> Void): ProbeRun {
		return command -> {
			final result: Result = run(command);
			keep(result.out + result.err);
			return result;
		};
	}

	/**
	 * Why a battery of `repo` runs no jvm probe, or null when it does: the compile runs when anything it reads moved since `base`;
	 * the whole probe runs whatever moved, since the landings before this one only compiled it, and needs `java`.
	 */
	public static function skip(repo: String, base: Null<String>, whole: Bool, off: Bool, run: ProbeRun): Null<String> {
		if (off) return '--no-jvm';
		if (whole) return run(cmd('java -version')).ok ? null : 'java is absent';
		if (base == null || !run(cmd('git -C $repo cat-file -e $base^{commit}')).ok) return 'no baseline commit to diff the core against';
		final moved: Result = run(cmd('git -C $repo diff --name-only --no-renames $base'));
		return moved.ok && !moved.lines().exists(GateTree.isJvmInput) ? 'neither src/ nor the probe moved since $base' : null;
	}

	/**
	 * The slice gate's row over `tree`: the compile when the change `moved` the core or the probe, its transcript in the file `log`
	 * and, when it is red, its errors under the table.
	 */
	public static function gated(moved: Bool, tree: String, run: ProbeRun, summary: Summary, log: String): Outcome {
		final kept: ProbeRun = keeping(run, text -> File.saveContent(log, text));
		final shown: ProbeRun = command -> {
			final build: Result = kept(command);
			if (!build.ok) summary.excerpt(Excerpt.errors(build.out + build.err));
			return build;
		};
		return moved ? compiled(tree, shown, summary.detail) : Skipped('neither src/ nor the probe changed');
	}

	private static inline function commands(): ProbeCommands {
		return JvmProbe.commands(new Args([]));
	}

	/** `why` as an open queue line: the one an earlier full battery left, or a new one. */
	private static function filed(why: String, filing: RedFiling, note: String -> Void): Outcome {
		final open: Null<QueueLine> = FileSystem.exists(filing.queue)
			? QueueFile.read(File.getContent(filing.queue)).find(line -> line.ended == '' && line.id.startsWith(ID_PREFIX))
			: null;
		if (open != null) {
			note('RED, already filed as ${open.id}: $why');
			return Passed;
		}
		final lesson: Lesson = lessonOf(why, filing.head);
		final refused: Null<String> = filing.sink(lesson);
		if (refused != null) return Failed('$why; not filed: $refused');
		note('RED, filed as ${lesson.id}: $why');
		return Passed;
	}

}
