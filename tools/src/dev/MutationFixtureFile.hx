package dev;

import anyparse.grammar.json.JsonFormat;
import sys.FileSystem;
import sys.io.File;

@:build(anyparse.macro.Build.buildParser(dev.MutationFixtureReport))
@:nullSafety(Strict) private class MutationFixtureParser {}

@:build(anyparse.macro.Build.buildWriter(dev.MutationFixtureReport, anyparse.format.WriteOptions))
@:nullSafety(Strict) private class MutationFixtureWriter {}

/** The fixture report travels next to the human-readable mutation log. */
@:nullSafety(Strict) final class MutationFixtureFile {

	public static final ENV: String = 'APQ_MUTATION_FIXTURE_REPORT';
	public static final SUFFIX: String = '.fixtures.json';

	/**
	 * The mutated runner writes this file itself, so it is written compact: the native door hands the whole report to the
	 * engine, and a cut in the JSON string or layout code under test cannot garble the evidence of its own run.
	 */
	public static function save(path: String, report: MutationFixtureReport): Void {
		File.saveContent(path, MutationFixtureWriter.write(report, JsonFormat.instance.compactWriteOptions));
	}

	public static function read(log: String): Null<MutationFixtureReport> {
		final path: String = log + SUFFIX;
		return FileSystem.exists(path) ? MutationFixtureParser.parse(File.getContent(path)) : null;
	}

	/** Preserve the per-slice records when opening the combined log. */
	public static function combine(log: String, slices: Array<String>): Void {
		final path: String = destination(log);
		final runs: Array<MutationFixtureRun> = [];
		for (slice in slices) {
			final report: Null<MutationFixtureReport> = try read(slice) catch (exception: haxe.Exception) return;
			if (report == null) return;
			for (part in report.runs) runs.push(part);
		}
		save(path, { runs: runs });
	}

	/** A retry must start with an empty fixture-report destination. */
	public static function destination(log: String): String {
		final path: String = log + SUFFIX;
		if (FileSystem.exists(path)) FileSystem.deleteFile(path);
		return path;
	}

	public static function move(from: String, to: String): Void {
		final source: String = from + SUFFIX;
		final target: String = destination(to);
		if (FileSystem.exists(source)) FileSystem.rename(source, target);
	}

}
