package dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import devkit.Command;
import devkit.Result;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/**
 * The one answer to "did the pipeline let a fix round land on the FIXES review it answered, as prose alone": reads what the state
 * `fix_scope` of `slice-pipeline` left of its decision and asks the same judge, the workflow engine's `fix_scope`, once more. The tags of
 * the list and the prose paths are that judge's to know, never this type's.
 */
@:nullSafety(Strict) final class ProseRound {

	/** What `fix_scope` leaves: the question its judge was asked, as `wf-validate` takes it, with the answer beside it. */
	public static final FILE: String = 'prose-round.json';

	/** The directory of `FILE`, as what follows the worktree's path. */
	public static final LOGS_SUFFIX: String = '-logs/prose-round';

	/** The judge: a state of the engine's own workflow for one task. */
	private static final STATE: String = 'fix_scope';

	/** Where the judge sends a round that needs no review. */
	private static final LANDS: String = 'look_route';

	/** Why the record in `dir` does not let the fix round from the commit `reviewed` to the commit `tip` land, or null when it does. */
	public static function refusal(dir: String, reviewed: String, tip: String): Null<String> {
		final file: String = Path.join([dir, FILE]);
		if (!FileSystem.exists(file)) return 'the pipeline let no fix round of it pass as prose, there is no $FILE';
		final context: Null<JValue> = JValueTools.at(parsed(File.getContent(file)), 'vars.context');
		final refused: String = JValueTools.stringAt(context, 'refused') ?? '$FILE does not say that the round passed';
		if (refused != '') return refused;
		final answered: Null<String> = JValueTools.stringAt(context, 'fix_reviewed_sha');
		if (answered != reviewed) return 'the prose round let through answers the review of $answered, not of $reviewed';
		final passed: Null<String> = JValueTools.stringAt(context, 'reviewed_sha');
		return passed != tip
			? 'the prose round was let through at $passed, the gate judged $tip'
			: judged(file, JValueTools.stringAt(context, 'engine') ?? '', JValueTools.stringAt(context, 'wt') ?? '');
	}

	/** Asks the judge of the engine at `root` the question in `file`; null when it lets the round pass. */
	private static function judged(file: String, root: String, tree: String): Null<String> {
		final script: Null<String> = WorkflowsRow.validator(root);
		if (script == null) return 'the workflow engine that judged the prose round is not at "$root" any more';
		// the judge takes a list once, and this mark of it is how it knows
		final seen: String = '$tree.log/fix_scope.seen';
		if (FileSystem.exists(seen)) FileSystem.deleteFile(seen);
		final run: Result = Command.of([
			script,
			'--exec-state',
			Path.join([root, 'templates/batch-task.yaml']),
			STATE,
			'--fixture',
			file
		])
			.run();
		if (!run.ok) return 'the workflow engine does not judge the prose round: ${run.firstError()}';
		return JValueTools.stringAt(parsed(run.out), 'target') == LANDS
			? null : 'asked again, the workflow engine finds more than prose in the round or in its FIXES list';
	}

	/** The document `text` holds, or null when it is none. */
	private static function parsed(text: String): Null<JValue> {
		return try JValueParser.parse(text) catch (_: Exception) null;
	}

}
