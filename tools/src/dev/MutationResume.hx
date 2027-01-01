package dev;

import anyparse.grammar.json.JsonFormat;
import anyparse.util.Compare;
import dev.MutantOperators.Mutant;
import dev.MutationCheck.TrackRow;
import dev.MutationCheck.TrackVerdict;
import haxe.Exception;
import haxe.crypto.Sha256;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

@:build(anyparse.macro.Build.buildParser(dev.MutationCheck.TrackVerdict))
@:nullSafety(Strict) private class ResumeParser {}

@:build(anyparse.macro.Build.buildWriter(dev.MutationCheck.TrackVerdict, anyparse.format.WriteOptions))
@:nullSafety(Strict) private class ResumeWriter {}

/** What the gate's table says of an automatic run: its lines as the run prints them. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef RunSummary = {

	/** What a run that found no mutant says in place of a total. */
	final ?plan: String;

	final ?total: String;
	final ?wall: String;
	final ?equivalent: String;

	/** The first control pin no mutant proved. */
	final ?unproved: String;

}

/** The structured record of an automatic mutation run: the verdicts it reused, and its summary once it has ended. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef ResumeResult = { final resumed: Int; final ?summary: RunSummary; }

@:build(anyparse.macro.Build.buildParser(dev.MutationResume.ResumeResult))
@:nullSafety(Strict) private class ResumeResultParser {}

@:build(anyparse.macro.Build.buildWriter(dev.MutationResume.ResumeResult, anyparse.format.WriteOptions))
@:nullSafety(Strict) private class ResumeResultWriter {}

/** The gate's destinations for one automatic command. */
typedef ResumeOptions = { final store: Null<String>; final progress: Null<String>; final ?result: String; }

/** The slot schedule and the verdicts already known before any slots start. */
typedef ResumeTracks = {
	final pending: Array<TrackRow>;
	final verdicts: Map<String, TrackVerdict>;
	final destinations: Map<String, String>;
}

/** A gate's completed automatic tracks, addressed by the inputs tested in a detached worktree. */
@:nullSafety(Strict) final class MutationResume {

	public static final STORE_VAR: String = 'APQ_MUTATION_VERDICT_STORE';
	public static final RESULT_VAR: String = 'APQ_MUTATION_RESUME_RESULT';

	private final _dir: String;

	private function new(dir: String) {
		_dir = dir;
	}

	/** A range track and an isolated fixture proof can run the same cut with different filters. */
	public function pathFor(mutant: Mutant, row: TrackRow): String {
		final key: String = digest([
			MutantSite.spell(mutant.address),
			mutant.mutator,
			mutant.find,
			mutant.replace,
			File.getContent(row.patch),
			row.filter,
			row.expected,
			row.killers
		]);
		return Path.join([_dir, '$key.json']);
	}

	/** The Git tree hashes all tracked sources, fixtures and build configuration at the tested commit. */
	public static function forTree(repo: String, tip: String, store: Null<String>): Null<MutationResume> {
		final root: String = store ?? '';
		if (root == '') return null;
		final tree: Null<String> = MutationReach.treeOf(repo, tip);
		if (tree == null) return null;
		final inputs: Array<String> = [
			'2',
			tree,
			BaseEngine.toolchain(),
			GateReuse.nodeVersion(),
			GateReuse.forkState(),
			Sys.getEnv('APQ_MUTATION_FALLBACK_SLICES') ?? '',
			Sys.getEnv('APQ_MUTATION_NO_NARROW') ?? ''
		];
		final scope: String = digest(inputs.concat(MutationSlot.timeoutInputs()));
		final dir: String = Path.join([FileSystem.absolutePath(root), scope]);
		FileSystem.createDirectory(dir);
		return new MutationResume(dir);
	}

	/** An absent or unreadable record leaves the track on the schedule. */
	public static function read(path: String): Null<TrackVerdict> {
		if (!FileSystem.exists(path)) return null;
		return try {
			final verdict: TrackVerdict = ResumeParser.parse(File.getContent(path));
			reusable(verdict.verdict) ? verdict : null;
		} catch (exception: Exception) {
			null;
		};
	}

	/** Publish before the parent collects the batch, so an interrupted run leaves complete records. */
	public static function publish(workroot: String, name: String, log: String, verdict: TrackVerdict): Void {
		if (!reusable(verdict.verdict)) return;
		final binding: String = bindingOf(workroot, name);
		if (!FileSystem.exists(binding)) return;
		try {
			final path: String = File.getContent(binding);
			final staging: String = '$path.${js.Node.process.pid}.tmp';
			final record: TrackVerdict = {
				verdict: verdict.verdict,
				detail: verdict.detail,
				evidence: verdict.evidence,
				failedFixtures: verdict.verdict == MutationSlot.HUNG ? [] : failuresOf(log)
			};
			File.saveContent(staging, ResumeWriter.write(record, JsonFormat.instance.defaultWriteOptions));
			FileSystem.rename(staging, path);
		} catch (exception: Exception) {
			Sys.stderr().writeString('dev mutation-auto: could not save verdict for $name: ${exception.message}\n');
		}
	}

	/** The exact failing fixture names, independent of the human verdict text. */
	public static function failuresOf(log: String): Array<String> {
		final fixtures: Null<MutationFixtureReport> = try MutationFixtureFile.read(log) catch (exception: Exception) null;
		return fixtures == null ? [] : [ for (run in fixtures.runs) for (fixture in run.fixtures) fixture.name ];
	}

	/** A slot reads its destination from the workroot it shares with the parent. */
	public static function bindingOf(workroot: String, name: String): String {
		return Path.join([workroot, '$name.resume']);
	}

	/** Resolve recorded verdicts before creating any slot worktrees. */
	public static function select(rows: Array<TrackRow>, pathFor: Null<TrackRow -> Null<String>>, ?result: String): ResumeTracks {
		if (pathFor == null) return { pending: rows, verdicts: [], destinations: [] };
		final selected: ResumeTracks = { pending: [], verdicts: [], destinations: [] };
		for (row in rows) {
			final path: Null<String> = pathFor(row);
			final prior: Null<TrackVerdict> = path == null ? null : read(path);
			if (prior != null) {
				selected.verdicts[row.name] = prior;
			} else {
				selected.pending.push(row);
				if (path != null) selected.destinations[row.name] = path;
			}
		}
		final count: Int = rows.length - selected.pending.length;
		saveResult(result, count);
		Sys.println('resumed: $count verdict(s)');
		return selected;
	}

	/** Consume the gate's destinations before the command starts reach and fixture subprocesses. */
	public static function takeOptions(): ResumeOptions {
		final options: ResumeOptions = {
			store: Sys.getEnv(STORE_VAR),
			progress: Sys.getEnv(MutationSlot.VERDICT_PROGRESS_VAR),
			result: Sys.getEnv(RESULT_VAR)
		};
		Sys.putEnv(RESULT_VAR, null);
		Sys.putEnv(STORE_VAR, null);
		Sys.putEnv(MutationSlot.VERDICT_PROGRESS_VAR, null);
		return options;
	}

	/** Leave the reused verdict count for the process that invoked mutation-auto. */
	public static function saveResult(path: Null<String>, count: Int): Void {
		if (path != null) File.saveContent(path, ResumeResultWriter.write({ resumed: count }, JsonFormat.instance.defaultWriteOptions));
	}

	/** The automatic command can leave no result if it failed before it could report. */
	public static function readResult(path: String): Null<ResumeResult> {
		return FileSystem.exists(path) ? ResumeResultParser.parse(File.getContent(path)) : null;
	}

	/**
	 * The fixture that killed the mutant whose verdict goes to `path` in the store's newest other tree, or null: the store keeps a
	 * directory per tree a gate tested, and a mutant whose cut, filter and killers did not change has the same file name in each.
	 */
	public static function priorKiller(path: String): Null<String> {
		final own: String = Path.directory(path);
		final root: String = Path.directory(own);
		final found: Array<String> = [ for (scope in FileSystem.readDirectory(root)) {
			final file: String = Path.join([root, scope, Path.withoutDirectory(path)]);
			if (scope != Path.withoutDirectory(own) && FileSystem.exists(file)) file;
		} ];
		found.sort(Compare.desc((file: String) -> FileSystem.stat(file).mtime.getTime()));
		final record: Null<TrackVerdict> = found.length == 0 ? null : read(found[0]);
		return record?.verdict == MutationAuto.KILLED ? (record?.failedFixtures ?? [])[0] : null;
	}

	/** How a run under `options` shows its gate that a step before the first verdict moves; null when no gate watches it. */
	public static function signOf(options: Null<ResumeOptions>): Null<BranchSign> {
		final progress: Null<String> = options?.progress;
		return progress == null ? null : new BranchSign(progress, SliceGate.AUTO_ROW);
	}

	/** Leave the summary of an ended run beside the reused count `path` holds already. */
	public static function saveSummary(path: Null<String>, summary: RunSummary): Void {
		if (path == null) return;
		final result: ResumeResult = { resumed: readResult(path)?.resumed ?? 0, summary: summary };
		File.saveContent(path, ResumeResultWriter.write(result, JsonFormat.instance.defaultWriteOptions));
	}

	private static function reusable(verdict: String): Bool {
		return verdict == MutationAuto.KILLED || verdict == MutationAuto.SURVIVED || verdict == MutationSlot.HUNG;
	}

	private static function digest(parts: Array<String>): String {
		return Sha256.encode(parts.map(part -> '${part.length}:$part').join(''));
	}

}
