package dev;

import anyparse.grammar.markdown.MarkdownParser;
import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Result;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;

/**
 * `dev cloud-take <digest>` — the one answer to "how does the queue line of a cloud brief get into the session's own queue": this
 * command adds it, never the model that read the brief, which once lost the gate that ends the run before the land. The task is read
 * from the session's transcript, where the brief stands as it was sent, or from a copy of it (`--brief`), and only the task whose
 * digest (`CloudBrief.digest`) the brief names is added.
 */
@:nullSafety(Strict) final class CloudTake {

	public static inline final USAGE: String = 'usage: dev cloud-take <digest> [--brief <file>] [--queue-cli <script>]';

	private static inline final EXIT_REFUSED: Int = 1;

	/** The header of a queue of one line whose JSON records merge as this repository's do. */
	private static final HEADER: Array<String> = ['overlap=files', 'record_merge=anyparse'];

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final brief: Null<String> = args.option('--brief');
		final script: String = args.option('--queue-cli') ?? LessonsFile.queueCli();
		final digest: String = args.positionals(['<digest>'])[0];
		final source: String = brief ?? transcript(Sys.getEnv);
		final texts: Array<String> = brief == null ? TokenTranscript.userTexts(source) : [File.getContent(source)];
		final task: Null<CloudTaskJson> = find(texts, digest);
		if (task == null) {
			Sys.stderr().writeString('cloud-take: refused, $source holds no task with the digest $digest\n');
			return EXIT_REFUSED;
		}
		final why: Null<String> = add(script, Repo.resolve(null), CloudBrief.row(task));
		if (why != null) {
			Sys.stderr().writeString('cloud-take: the queue CLI refused ${task.id}: $why\n');
			return EXIT_REFUSED;
		}
		Sys.println('${task.id} added, human_gate ${task.humanGate}');
		return 0;
	}

	/** The task with `digest` among the JSON blocks of `texts`, or null: a block that was changed on its way has another one. */
	public static function find(texts: Array<String>, digest: String): Null<CloudTaskJson> {
		for (text in texts) for (block in MarkdownParser.parse(text).blocks) switch block {
			case Fence({ code: Backtick3(code) }) if (code.info.language.name == 'json'):
				final task: Null<CloudTaskJson> = read(code.body.text);
				if (task != null && CloudBrief.digest(task) == digest) return task;
			case _:
		}
		return null;
	}

	/** The transcript of the session this command runs in. */
	public static function transcript(env: (name: String) -> Null<String>): String {
		final session: Null<String> = env('CLAUDE_CODE_SESSION_ID');
		if (session == null || session == '')
			throw new UsageError('no CLAUDE_CODE_SESSION_ID to find the transcript by, name the brief (--brief)');
		final projects: String = Path.join([
			env('CLAUDE_CONFIG_DIR') ?? Path.join([env('HOME') ?? '', '.claude']),
			'projects'
		]);
		final files: Array<String> = FileSystem.readDirectory(projects).map(project -> Path.join([projects, project, '$session.jsonl']));
		return files.find(FileSystem.exists) ?? throw new Exception('$projects has no transcript of the session $session');
	}

	/** Adds `row` to the queue of `repo`, made by the first add, and sets its header; the reason of a refusal, or null. */
	private static function add(script: String, repo: String, row: String): Null<String> {
		for (words in [['--add', row]].concat(HEADER.map(pair -> ['--header-set', pair]))) {
			final run: Result = cmd('$script $words').at(repo).run();
			if (!run.ok) return run.firstError();
		}
		return null;
	}

	/** The task a JSON block spells, or null for a block that spells something else. */
	private static function read(json: String): Null<CloudTaskJson> {
		return try CloudTaskJsonParser.parse(json) catch (_: Exception) null;
	}

}
