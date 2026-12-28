package unit.dev;

import anyparse.grammar.json.JEntry;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;
import dev.Release;
import dev.ReleaseWorld;
import devkit.Args;
import devkit.Cmd.cmd;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using Lambda;
using StringTools;

/** What one step answered. */
typedef StepRun = { final status: Int; final out: String; final err: String; }

/** One run of the release workflow as GitHub lists it. */
typedef StandInRun = {
	final id: Int;
	final event: String;
	final branch: String;
	final sha: String;
	final status: String;
	final conclusion: Null<String>;
	final attempt: Int;
}

/**
 * The world of a release in a scratch directory: a checkout whose `origin` is a bare repository beside it, holding release
 * 1.0.0 and one commit after it, and the two registries and GitHub as fields a test sets. git is the real one.
 */
@:nullSafety(Strict) final class ReleaseStandIn {

	/** The day it is in every test. */
	public static final TODAY: String = '2026-03-04';

	/** The changelog of the checkout, up to the section a test adds. */
	public static final CHANGELOG: String = '# Changelog\n\nWhat each release brings.\n\n## 1.0.0 (2026-01-02)\n\nFirst.\n';

	public var pauses(default, null): Int = 0;

	/** The versions npm shows, and those it once had besides them. */
	public final published: Array<String> = ['1.0.0'];

	public final unpublished: Array<String> = [];

	/** The versions of haxelib, and the status its page of any other one answers. */
	public final haxelib: Array<String> = ['1.0.0'];

	/** What `gh` prints for the log of a failed job, by the job's place in `jobs`, the first being 1. */
	public final logs: Map<String, String> = [];

	public final repo: String;
	public final origin: String;

	/** Whether npm shows a version the release workflow published. */
	public var byWorkflow: Bool = true;

	public var missing: Int = 404;

	/** The runs GitHub lists, the newest first. */
	public var runs: Array<StandInRun> = [];

	/** The jobs of every run, each `<name>=<conclusion>`. */
	public var jobs: Array<String> = [];

	/** The GitHub releases, by tag. */
	public var pages: Map<String, String> = [];

	/** What `gh` was asked to start, one line per call. */
	public var started: Array<String> = [];

	/** Run once per `pause`, in order: what the world does while a step waits. */
	public var meanwhile: Array<() -> Void> = [];

	/** The status npm answers with. */
	public var npmStatus: Int = 200;

	/** Whether every call of `gh` fails. */
	public var ghFails: Bool = false;

	/** The scrub list, or empty for none. */
	public var scrubList: String;

	private final _dir: TempDir;

	public function new(dir: TempDir) {
		_dir = dir;
		repo = dir.file('main');
		origin = dir.file('origin.git');
		scrubList = dir.file('scrub.txt');
		File.saveContent(scrubList, 'Hush==>x\n');
		FileSystem.createDirectory(repo);
		git(['init', '--quiet', '--initial-branch', 'main']);
		cmd('git init --quiet --bare --initial-branch main $origin').run().check();
		git(['remote', 'add', 'origin', origin]);
		commit('CHANGELOG.md', CHANGELOG, 'the first release');
		git(['tag', 'v1.0.0']);
		commit('a.txt', 'a', 'a fix');
		git(['push', '--quiet', 'origin', 'main', 'v1.0.0']);
	}

	/** One step of the release, `words` as `dev release` takes them. */
	public function step(words: Array<String>): StepRun {
		return captured(() -> Release.run(new Args(words), world()));
	}

	/** What `use` answers and prints. */
	public function captured(use: () -> Int): StepRun {
		var status: Int = -1;
		var out: String = '';
		final err: String = CliFixture.captureStderr(() -> out = CliFixture.captureStdout(() -> status = use()));
		return { status: status, out: out, err: err };
	}

	/** The section of 1.1.0 landed and pushed, and the commit it made. */
	public function ready(): String {
		commit('CHANGELOG.md', CHANGELOG.replace('## 1.0.0', '## 1.1.0 ($TODAY)\n\nFaster.\n\n## 1.0.0'), 'changelog');
		git(['push', '--quiet', 'origin', 'main']);
		return head();
	}

	/** `ready`, and the tag v1.1.0 pushed at its commit. */
	public function tagged(): String {
		final at: String = ready();
		git(['push', '--quiet', 'origin', '$at:refs/tags/v1.1.0']);
		return at;
	}

	/** A run the push of v1.1.0 started at `sha`. */
	public function pushRun(id: Int, sha: String, status: String, ?conclusion: String, attempt: Int = 1): StandInRun {
		return {
			id: id,
			event: 'push',
			branch: 'v1.1.0',
			sha: sha,
			status: status,
			conclusion: conclusion,
			attempt: attempt
		};
	}

	/** A run of the CI that the push of main at `sha` started. */
	public function mainRun(id: Int, sha: String, status: String, ?conclusion: String): StandInRun {
		return {
			id: id,
			event: 'push',
			branch: 'main',
			sha: sha,
			status: status,
			conclusion: conclusion,
			attempt: 1
		};
	}

	/** A run started by hand. */
	public function handRun(id: Int, status: String, ?conclusion: String): StandInRun {
		return {
			id: id,
			event: 'workflow_dispatch',
			branch: 'main',
			sha: 'any',
			status: status,
			conclusion: conclusion,
			attempt: 1
		};
	}

	public function commit(file: String, text: String, message: String): Void {
		File.saveContent(Path.join([repo, file]), text);
		git(['add', file]);
		git(['commit', '--quiet', '-m', message]);
	}

	/** Runs git in the checkout. */
	public function git(words: Array<String>): Void {
		cmd('git -c user.name=t -c user.email=t@example.com -C $repo $words').run().check();
	}

	public function head(): String {
		return cmd('git -C $repo rev-parse HEAD').text().trim();
	}

	/** The commit `ref` of origin stands at; empty when it has none. */
	public function onOrigin(ref: String): String {
		return cmd('git -C $origin rev-parse --quiet --verify $ref').run().out.trim();
	}

	public function world(): ReleaseWorld {
		return {
			repo: repo,
			gh: gh,
			get: get,
			env: name -> name == 'ANYPARSE_SCRUB_LIST' ? scrubList : null,
			pause: _ -> {
				pauses++;
				final next: Null<() -> Void> = meanwhile.shift();
				if (next != null) next();
			},
			today: TODAY
		};
	}

	/** Has origin refuse every push below `refs`, as a rule of the repository would. */
	public function close(refs: String): Void {
		cmd('git -C $origin config receive.hideRefs $refs').run().check();
	}

	/** Has origin take every push again. */
	public function open(): Void {
		cmd('git -C $origin config --unset receive.hideRefs').run().check();
	}

	/** Pushes main as another checkout would: git moves `origin/main` here for a push to origin by its name or its own URL only. */
	public function pushUnseen(): Void {
		git(['push', '--quiet', 'file://$origin', 'main']);
	}

	/** Has origin take every push of the checkout and end its call as a failure, as a connection lost right after the update does. */
	public function loseAnswers(): Void {
		git([
			'config',
			'remote.origin.receivepack',
			'taken() { git receive-pack "$$@"; return 1; }; taken'
		]);
	}

	private function get(url: String): HttpAnswer {
		if (!url.startsWith('https://lib.haxe.org/p/anyparse/')) return { status: npmStatus, body: npm() };
		final known: Bool = haxelib.exists(version -> url == 'https://lib.haxe.org/p/anyparse/$version/');
		return { status: known ? 200 : missing, body: '' };
	}

	private function npm(): String {
		final provenance: JValue = JObject([JValueTools.entry('provenance', JObject([]))]);
		final dist: JValue = JObject(byWorkflow ? [JValueTools.entry('attestations', provenance)] : []);
		final version: JValue = JObject([JValueTools.entry('dist', dist)]);
		final times: Array<JEntry> = ['created'].concat(published).concat(unpublished).map(JValueTools.entry.bind(_, JString('t')));
		return JValueWriter.write(JObject([
			JValueTools.entry('versions', JObject(published.map(JValueTools.entry.bind(_, version)))),
			JValueTools.entry('time', JObject(times))
		]));
	}

	private function gh(words: Array<String>): String {
		if (ghFails) throw new Exception('gh failed');
		if (words[1] == 'view') return logs[words[3]] ?? throw new Exception('gh has no log of ${words[3]}');
		if (words[0] != 'api') {
			started.push(words.join(' '));
			return '';
		}
		final path: String = words[1];
		return JValueWriter.write(if (
			path.contains('/workflows/release.yml/runs') || path.contains('/workflows/ci.yml/runs?branch=main&event=push&')
		)
			JObject([JValueTools.entry('workflow_runs', JArray(runs.map(run)))])
		else if (path.contains('/jobs'))
			JObject([
				JValueTools.entry('jobs', JArray([ for (n => entry in jobs) job(n + 1, entry) ]))
			])
		else if (path.contains('/releases'))
			JArray([
				for (tag => body in pages)
					JObject([
						JValueTools.entry('tag_name', JString(tag)),
						JValueTools.entry('body', JString(body))
					])
			])
		else
			throw new Exception('gh was asked $path'));
	}

	private static function run(run: StandInRun): JValue {
		return JObject([
			JValueTools.entry('id', JNumber(run.id)),
			JValueTools.entry('event', JString(run.event)),
			JValueTools.entry('head_branch', JString(run.branch)),
			JValueTools.entry('head_sha', JString(run.sha)),
			JValueTools.entry('status', JString(run.status)),
			JValueTools.entry('conclusion', run.conclusion == null ? JNull : JString(run.conclusion)),
			JValueTools.entry('run_attempt', JNumber(run.attempt)),
			JValueTools.entry('html_url', JString('https://github.com/run/${run.id}'))
		]);
	}

	private static function job(id: Int, entry: String): JValue {
		final cut: Int = entry.lastIndexOf('=');
		return JObject([
			JValueTools.entry('id', JNumber(id)),
			JValueTools.entry('name', JString(entry.substr(0, cut))),
			JValueTools.entry('conclusion', JString(entry.substr(cut + 1)))
		]);
	}

}
