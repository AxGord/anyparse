package dev;

import anyparse.grammar.json.JsonFormat;
import dev.QueueFile.QueueLine;
import dev.QueueFile.QueueNote;
import dev.ScrubGuard.Rule;
import devkit.Args;
import haxe.Exception;
import haxe.crypto.Sha1;
import haxe.io.Path;
import sys.io.File;

using Lambda;
using StringTools;

/**
 * `dev cloud-brief <ID>` — the one answer to "what brief does a cloud session get for a queue line": the committed template
 * `TEMPLATE` with the line as the task the session adds to its own queue, and with the names of the files it returns. The brief
 * alone goes to stdout (or to `--out`), everything else to stderr; a line the brief cannot carry whole is refused, exit 1.
 */
@:nullSafety(Strict) final class CloudBrief {

	public static inline final USAGE: String = 'usage: dev cloud-brief <ID> [--queue <file>] [--out <file>] [--private-names <file>]';

	/** What every brief says; its marks are the keys of `marks` and `TASK_MARK`. */
	public static final TEMPLATE: String = 'tools/cloud/brief.md';

	/** The session's own account of its run: line 1 says whether there is a result to land. */
	public static final RUN: String = 'run.md';

	public static final REVIEW: String = 'review.md';

	/** The files a result takes from the slice's logs, each as what follows the worktree's path. `returned` names all. */
	public static final LOG_FILES: Array<String> = [GateReuse.FILE, GateReuse.SWEEP, SliceGate.TABLE_FILE]
		.map(name -> '${GateReuse.LOGS_SUFFIX}/$name')
		.concat(['report.md', REVIEW, 'recon.md'].concat(LessonsFile.FILES).map(name -> '-logs/$name'));

	private static inline final EXIT_REFUSED: Int = 1;

	/** The one workflow the template drives. */
	private static final WORKFLOW: String = 'slice-pipeline';

	private static final TASK_MARK: String = '{{TASK}}';

	/** What `QueueFile` answers for a note whose text is a block. */
	private static final UNREAD_NOTE: String = '|-';

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final repo: String = Repo.resolve(null);
		final queue: String = args.option('--queue') ?? ReconFacts.queueOf(repo);
		final out: Null<String> = args.option('--out');
		final names: Null<String> = args.option('--private-names') ?? Sys.getEnv('ANYPARSE_SCRUB_LIST');
		final id: String = args.positionals(['<ID>'])[0];
		final line: Null<QueueLine> = QueueFile.find(File.getContent(queue), id);
		if (line == null) return refused('$queue has no line $id');
		final why: Null<String> = refusal(line, ReconFacts.mainOf(repo));
		if (why != null) return refused('$id: $why');
		final brief: String = compose(File.getContent(Path.join([repo, TEMPLATE])), line);
		final rules: Null<Array<Rule>> = LessonsFile.privateRules(names);
		if (rules == null) say('no private-names list (--private-names, or ANYPARSE_SCRUB_LIST), that check was skipped');
		final hits: Array<String> = ScrubGuard.scan('brief', brief, rules ?? []);
		if (hits.length > 0)
			return refused('$id: the private-names list matches (${hits.join(', ')}), and a result is pushed to a public branch');
		if (out == null) {
			Sys.print(brief);
		} else {
			File.saveContent(out, brief);
			Sys.println(out);
		}
		return 0;
	}

	/**
	 * Why no brief stands for `line`, or null: it runs another workflow, its repository is not the one whose main checkout is `main`,
	 * or a part of it would be lost.
	 */
	public static function refusal(line: QueueLine, main: String): Null<String> {
		return if (line.workflow != '' && line.workflow != WORKFLOW)
			'it runs the workflow ${line.workflow}, the brief drives $WORKFLOW'
		else if (line.repo != '' && Path.normalize(line.repo) != main)
			'it belongs to the repository ${line.repo}'
		else if (Std.parseInt(line.difficulty) == null)
			'it has no difficulty, which a queue line needs to be taken'
		else if (line.sweep != '')
			'it has a sweep command, which the brief does not carry'
		else if (line.notes.exists(note -> note.text == UNREAD_NOTE))
			'a note of it is a text block, which the queue reader does not read'
		else
			null;
	}

	/** `template` filled for `line`. A mark nobody fills, or a template without one place for the task, is refused. */
	public static function compose(template: String, line: QueueLine): String {
		final task: CloudTaskJson = task(line);
		var filled: String = template;
		for (mark => value in marks(task)) filled = filled.replace(mark, value);
		// the task goes in last: its text may hold braces of its own
		final parts: Array<String> = filled.split(TASK_MARK);
		if (parts.length != 2) throw new Exception('$TEMPLATE needs one $TASK_MARK, it has ${parts.length - 1}');
		if (parts.exists(part -> part.contains('{{'))) throw new Exception('$TEMPLATE holds a mark that nothing fills');
		return parts.join(CloudTaskJsonWriter.write(task, JsonFormat.instance.expandedWriteOptions).rtrim());
	}

	/** The names of every file a result may hold. */
	public static function returned(): Array<String> {
		return [RUN, LandCloud.PATCH].concat(LOG_FILES.map(Path.withoutDirectory));
	}

	/** The line as the session's queue takes it: alone there, so without its `after:`, and with the gate that stops it before the land. */
	public static function task(line: QueueLine): CloudTaskJson {
		return {
			id: line.id,
			status: 'pending',
			difficulty: Std.parseInt(line.difficulty) ?? 0,
			kind: line.kind == '' ? 'feature' : line.kind,
			priority: 'high',
			humanGate: 'look',
			touches: line.touches,
			owner: line.owner == '' ? null : line.owner,
			text: noted(line.text, line.notes)
		};
	}

	/** The one-line document of `task`, which the session's queue takes. */
	public static function row(task: CloudTaskJson): String {
		return CloudTaskJsonWriter.write(task, JsonFormat.instance.compactWriteOptions).rtrim();
	}

	/** What `CloudTake` knows an unchanged `task` by, however its JSON is laid out. */
	public static function digest(task: CloudTaskJson): String {
		return Sha1.encode(row(task));
	}

	private static function noted(text: String, notes: Array<QueueNote>): String {
		return notes.length == 0
			? text : '$text\nNotes of the line:\n${notes.map(note -> '- ${note.date} ${note.from}: ${note.text}').join('\n')}';
	}

	private static function marks(task: CloudTaskJson): Map<String, String> {
		return [
			'{{ID}}' => task.id,
			'{{DIGEST}}' => digest(task),
			'{{LOG_FILES}}' => LOG_FILES.join(' '),
			'{{PATCH}}' => LandCloud.PATCH,
			'{{RECORD}}' => GateReuse.FILE,
			'{{REVIEW}}' => REVIEW,
			'{{RUN}}' => RUN,
			'{{WORKFLOW}}' => WORKFLOW
		];
	}

	private static function refused(why: String): Int {
		say('refused, $why');
		return EXIT_REFUSED;
	}

	private static function say(what: String): Void {
		Sys.stderr().writeString('cloud-brief: $what\n');
	}

}
