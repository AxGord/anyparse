package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import dev.Binaries;
import dev.MainPull;
import dev.MainPush;
import dev.MutantRecheck;
import dev.PrivateDeclaration;
import devkit.Args;
import devkit.Command;
import haxe.PosInfos;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.dev.ReleaseStandIn.StepRun;
import unit.dev.WorkflowStates.WorkflowState;

using StringTools;

/** A slice's worktree beside the main checkout of a stand-in, and the sync states of the tracked workflows run in it. */
private typedef SyncedSlice = {

	final world: ReleaseStandIn;
	final tree: String;

	/** The root of the workflow engine that runs the steps. */
	final engine: String;

	/** What the worker's session holds: the keys its steps set. */
	final context: Map<String, String>;

	/** What the last step printed on stdout. */
	var out: String;

}

/**
 * `dev main-pull` on a checkout whose origin is a bare repository beside it, and the sync states of the workflows that call it:
 * their real commands run on a slice's worktree, with a stand-in for the main checkout's two binaries that notes each call.
 */
@:nullSafety(Strict) final class MainPullTest extends Test {

	private static final WORKER: String = '.claude/workflows/slice-worker.yaml';
	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final SLICE: String = 'SYNC';
	private static final SETTLED: String = 'settled.json';
	private static final LEFT: String = 'left.json';
	private static final THEIRS: String = 'main\n';

	/** The word of the stand-in for a pull that moved main. */
	private static final PULLED: String = 'the stand-in moved main';

	/** `dev.js`: notes the call, and a pull moves main as the command does; the file `broken` beside the checkout makes it fail. */
	private static final DEV: String = "const cp = require('child_process'), fs = require('fs'), a = process.argv.slice(2);\n"
		+ "const repo = a[a.indexOf('--repo') + 1], git = words => cp.execSync('git -C ' + repo + ' ' + words).toString();\n"
		+ "const tools = a.includes('--tools'); fs.appendFileSync(repo + '/../calls.txt', tools ? 'tools\\n' : 'pull\\n');\n"
		+ "if (fs.existsSync(repo + '/../broken')) { console.error('the stand-in broke'); process.exit(2); }\n"
		+ "if (!tools) { const from = git('rev-parse main'); git('fetch --quiet origin main'); git('merge --quiet --ff-only FETCH_HEAD');\n"
		+ "if (git('rev-parse main') !== from) console.log('the stand-in moved main'); }\n";

	/** `apq.js`: a merge driver that settles every file but `left.json`. */
	private static final APQ: String = "const fs = require('fs'), a = process.argv, path = a[a.indexOf('--path') + 1];\n"
		+ "fs.appendFileSync(__dirname + '/../../calls.txt', 'driver ' + path + '\\n');\n"
		+ "if (path === 'left.json') process.exitCode = 1; else fs.writeFileSync(a[4], 'by the driver\\n');\n";

	private var _declared: String = '';

	public function setup(): Void {
		_declared = Sys.getEnv(PrivateDeclaration.VAR) ?? '';
		Sys.putEnv(PrivateDeclaration.VAR, 'none');
	}

	public function teardown(): Void {
		Sys.putEnv(PrivateDeclaration.VAR, _declared);
	}

	@:pin('control')
	@:killer('M-MAIN-PULL-NOT-MOVED')
	public function testAMainBehindOriginsIsMovedToIt(): Void {
		inWorld(world -> {
			final from: String = world.head();
			landElsewhere(world, ['a.txt' => 'b']);
			final to: String = world.onOrigin('main');
			said(world, 'local main: moved from $from to $to, origin\'s\n');
			Assert.equals(to, world.head());
			Assert.equals('b', File.getContent('${world.repo}/a.txt'));
			said(world, 'local main: at $to, origin has nothing newer\n');
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PULL-DIVERGED-TRIED')
	public function testAMainThatPartedFromOriginsStays(): Void {
		inWorld(world -> {
			landElsewhere(world, ['a.txt' => 'b']);
			world.commit('a.txt', 'c', 'work of this checkout');
			stays(world, 'only a fast-forward is taken');
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PULL-RESETS')
	public function testAnEditInTheMainCheckoutIsNotLost(): Void {
		inWorld(world -> {
			landElsewhere(world, ['a.txt' => 'b']);
			File.saveContent('${world.repo}/a.txt', 'an edit');
			stays(world, 'the fast-forward to ');
			Assert.equals('an edit', File.getContent('${world.repo}/a.txt'));
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PULL-NO-ANSWER-UNSAID')
	public function testAnOriginOutOfReachLeavesTheRunOnItsMain(): Void {
		inWorld(world -> {
			world.git(['remote', 'set-url', 'origin', '${world.origin}.gone']);
			stays(world, 'the run goes on with it: origin did not answer');
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PULL-ANY-BRANCH')
	public function testACheckoutOnAnotherBranchIsNotMoved(): Void {
		inWorld(world -> {
			landElsewhere(world, ['a.txt' => 'b']);
			world.git(['checkout', '--quiet', '-b', 'other']);
			stays(world, 'has refs/heads/other checked out');
		});
	}

	/** Origin is not even asked: the ref a fetch moves stands where it stood. */
	@:pin('control')
	@:killer('M-MAIN-PULL-EVERYWHERE')
	public function testAMachineThatIsNoCloudCheckoutAsksNothing(): Void {
		inWorld(world -> {
			Sys.putEnv(PrivateDeclaration.VAR, '');
			final at: String = world.head();
			landElsewhere(world, ['a.txt' => 'b']);
			said(world, '');
			Assert.equals(at, world.head());
			Assert.equals(at, CloudResultFixture.git(world.repo, ['rev-parse', MainPush.PUBLISHED]));
			said(world, '', ['--tools', '${world.repo}/../tools.log']);
			Assert.isFalse(FileSystem.exists('${world.repo}/../tools.log'));
		});
	}

	@:pin('control')
	@:killer('M-MAIN-PULL-TOOLS-NOT-BUILT')
	@:killer('M-MAIN-PULL-TOOLS-TWO-CALLS')
	public function testTheToolsAreBuiltOnceForTheMainTheyStandOn(): Void {
		inWorld(world -> {
			final log: String = '${world.repo}/../tools.log';
			for (dir in ['bin', 'tools']) FileSystem.createDirectory('${world.repo}/$dir');
			world.commit('.gitignore', 'bin/*.js\n', 'binaries are no content');
			world.commit('bin/apq-js.hxml', '-cp .\n-main Tool\n-js bin/apq.js\n', 'the engine');
			world.commit('tools/dev.hxml', '-cp .\n-main Tool\n-js bin/dev.js\n', 'the developer tools');
			world.commit('Tool.hx', toolSaying('"old"'), 'their source');
			said(world, '', ['--tools', log]);
			landElsewhere(world, ['Tool.hx' => toolSaying('"new"')]);
			Assert.equals(0, pulled(world, []).status);
			for (name in ['apq', 'dev'])
				Assert.stringContains('"old"', File.getContent('${world.repo}/bin/$name.js'), 'a pull alone builds nothing');
			said(world, '', ['--tools', log]);
			for (name in ['apq', 'dev']) Assert.stringContains('"new"', File.getContent('${world.repo}/bin/$name.js'));
			said(world, '', ['--tools', log]);
			Assert.same(
				[ for (hxml in ['bin/apq-js.hxml', 'tools/dev.hxml']) 'haxe $hxml: ${Binaries.CURRENT}' ],
				File.getContent(log).split('\n'), 'both are the build of main\'s content already'
			);
			world.commit('Tool.hx', toolSaying('new Unknown()'), 'a main that does not compile');
			final red: StepRun = pulled(world, ['--tools', log]);
			Assert.equals(0, red.status, 'the run goes on');
			Assert.stringContains('their build failed ($log)', red.out);
		});
	}

	/** Main moved on origin only: each sync point brings it here, builds the tools of it, and then rebases through them. */
	@:pin('guard')
	public function testEverySyncPointRebasesOntoTheMainOfOrigin(): Void {
		for (point => next in ['sync_start' => 'baseline_kept', 'sync_gate' => 'gate_baseline']) withSlice(slice -> {
			edited(slice, SETTLED);
			landElsewhere(slice.world, [SETTLED => THEIRS, 'theirs.txt' => THEIRS]);
			Assert.same(throughARebase(point, next), walked(slice, point), slice.out);
			Assert.equals(slice.world.onOrigin('main'), CloudResultFixture.git(slice.tree, ['rev-parse', 'HEAD^']));
			Assert.equals('by the driver\n', File.getContent('${slice.tree}/$SETTLED'));
			Assert.equals('pull\ntools\ndriver $SETTLED\n', calls(slice));
			final report: String = slice.context['sync_report'] ?? '';
			Assert.stringContains(PULLED, report);
			Assert.stringContains('SYNCED onto main', report);
		});
	}

	/** A conflict sets no key, and yet the worker goes on from the sync point it came from. */
	@:pin('guard')
	public function testOnlyThePlacesTheDriverLeftGoToTheWorker(): Void {
		for (point => next in ['sync_start' => 'baseline_kept', 'sync_gate' => 'gate_baseline']) withSlice(slice -> {
			slice.context['sync_from'] = point == 'sync_gate' ? 'start' : 'gate';
			for (file in [SETTLED, LEFT]) edited(slice, file);
			landElsewhere(slice.world, [SETTLED => THEIRS, LEFT => THEIRS]);
			Assert.same(throughARebase(point, 'sync_conflict'), walked(slice, point), slice.out);
			Assert.stringContains(PULLED, slice.out);
			Assert.stringContains('conflict: $LEFT', slice.out);
			Assert.isFalse(slice.out.contains('conflict: $SETTLED'), slice.out);
			Assert.same(['sync_resume', 'sync_conflict'], walked(slice, 'sync_resume'), 'the rebase is still open');
			File.saveContent('${slice.tree}/$LEFT', 'by the worker\n');
			CloudResultFixture.tell(slice.tree, ['add', LEFT]);
			CloudResultFixture.tell(slice.tree, ['-c', 'core.editor=true', 'rebase', '--continue']);
			Assert.same(['sync_resume', next], walked(slice, 'sync_resume'), slice.out);
		});
	}

	@:pin('guard')
	public function testAMainThatDidNotMoveIsReportedAsBefore(): Void {
		withSlice(slice -> {
			Assert.same(['sync_gate', 'sync_gate_probe', 'gate_baseline'], walked(slice, 'sync_gate'));
			Assert.equals('sync: on main ${short(slice)}\n', slice.context['sync_report']);
			Assert.equals('pull\n', calls(slice));
		});
	}

	@:pin('guard')
	public function testAPullThatBrokeIsToldAndTheSyncGoesOn(): Void {
		withSlice(slice -> {
			File.saveContent('${slice.world.repo}/../broken', '');
			Assert.same(['sync_gate', 'sync_gate_probe', 'gate_baseline'], walked(slice, 'sync_gate'));
			Assert.equals('the stand-in broke\nsync: on main ${short(slice)}\n', slice.context['sync_report']);
		});
	}

	@:pin('guard')
	public function testTheRebaseBeforeANewGateTakesTheMainOfOrigin(): Void {
		withSlice(slice -> {
			edited(slice, SETTLED);
			landElsewhere(slice.world, [SETTLED => THEIRS]);
			Assert.equals('regate', stepped(slice, PIPELINE, 'rebase_regate'), slice.out);
			Assert.equals(slice.world.onOrigin('main'), CloudResultFixture.git(slice.tree, ['rev-parse', 'HEAD^']));
			Assert.equals('pull\ntools\ndriver $SETTLED\n', calls(slice));
			Assert.stringContains(PULLED, slice.out);
		});
	}

	/** A main that moves while a gate runs asks for no other gate: only the commit step leads to the sync before it. */
	@:pin('guard')
	public function testNoGateLeadsBackToASync(): Void {
		WorkflowStates.with(
			WORKER,
			states ->
				Assert.same(['commit'], [ for (name => state in states) if (WorkflowStates.targetsOf(state).contains('sync_gate')) name ])
		);
	}

	/** The workflows name the main checkout with `--repo`: the command runs in the slice's worktree. */
	@:pin('control')
	@:killer('M-MAIN-PULL-REPO-IGNORED')
	public function testTheCommandMovesTheCheckoutItIsGiven(): Void {
		inWorld(world -> {
			landElsewhere(world, ['a.txt' => 'b']);
			final to: String = world.onOrigin('main');
			final run: StepRun = world.captured(MainPull.main.bind(['--repo', world.repo]));
			Assert.stringContains(' to $to, origin\'s', run.out);
			Assert.equals(to, world.head());
		});
	}

	/** A mistyped option stops the command before it moves anything, on a machine that is no cloud checkout as well. */
	public function testAnUnknownOptionStopsTheCommand(): Void {
		for (declared in ['none', '']) inWorld(world -> {
			Sys.putEnv(PrivateDeclaration.VAR, declared);
			landElsewhere(world, ['a.txt' => 'b']);
			final at: String = world.head();
			var said: String = '';
			try
				MainPull.main(['--repo', world.repo, '--tool'])
			catch (exception: UsageError)
				said = exception.message;
			Assert.equals('unknown option --tool', said);
			Assert.equals(at, world.head());
		});
	}

	/** A rebase would make every mutant run again, so a main that moved waits while tests alone close the open ones. */
	@:pin('guard')
	public function testAMainThatMovedWaitsWhileTestsCloseTheOpenMutants(): Void {
		withSlice(slice -> {
			function head(): String return CloudResultFixture.git(slice.tree, ['rev-parse', 'HEAD']);
			final base: String = CloudResultFixture.git(slice.tree, ['rev-parse', 'HEAD^']);
			final logs: String = '${slice.tree}-logs/slice-gate';
			final tip: String = head();
			function record(from: String, open: Array<String>): Void MutantRecheck.save('$logs/${MutantRecheck.FILE}', {
				base: from,
				tip: tip,
				mutants: [],
				lastTip: tip,
				open: open
			});
			FileSystem.createDirectory(logs);
			landElsewhere(slice.world, ['theirs.txt' => THEIRS]);
			record(base, ['SURVIVED a row']);
			Assert.same(['sync_gate', 'sync_gate_probe', 'sync_gate_hold', 'gate_baseline'], walked(slice, 'sync_gate'), slice.out);
			Assert.equals(tip, head(), 'the slice stands on its base');
			Assert.equals('sync_gate_hold', stepped(slice, WORKER, 'sync_gate_probe'));
			for (ready in [() -> record(base, []), () -> record(tip, ['SURVIVED a row'])]) {
				ready();
				Assert.equals('sync_gate_run', stepped(slice, WORKER, 'sync_gate_hold'));
			}
			record(base, ['SURVIVED a row']);
			FileSystem.createDirectory('${slice.tree}/src');
			File.saveContent('${slice.tree}/src/code.txt', 'code\n');
			CloudResultFixture.tell(slice.tree, ['add', 'src/code.txt']);
			CloudResultFixture.tell(slice.tree, ['commit', '--quiet', '--amend', '--no-edit']);
			Assert.same(
				throughARebase('sync_gate', 'gate_baseline'), walked(slice, 'sync_gate'), 'the code changed: every mutant runs anyway'
			);
		});
	}

	private static function toolSaying(value: String): String {
		return 'class Tool {\n\tstatic function main() {\n\t\ttrace($value);\n\t}\n}\n';
	}

	/** Has main take a commit that writes `files` by path and leaves that commit on origin alone. */
	private static function landElsewhere(world: ReleaseStandIn, files: Map<String, String>): Void {
		for (path => text in files) File.saveContent('${world.repo}/$path', text);
		world.git(['add', '--all']);
		world.git(['commit', '--quiet', '-m', 'a land elsewhere']);
		world.pushUnseen();
		world.git(['reset', '--quiet', '--hard', 'HEAD^']);
	}

	private static function pulled(world: ReleaseStandIn, words: Array<String>): StepRun {
		return world.captured(() -> MainPull.run(new Args(words), world.world()));
	}

	/** Asserts all that the command prints; it ends 0. */
	private static function said(world: ReleaseStandIn, expected: String, ?words: Array<String>): Void {
		final run: StepRun = pulled(world, words ?? []);
		Assert.equals(expected, run.out);
		Assert.equals(0, run.status);
	}

	/** Asserts that main is not moved, for the reason `why`, and that the command ends 0 all the same. */
	private static function stays(world: ReleaseStandIn, why: String): Void {
		final before: String = CloudResultFixture.git(world.repo, ['rev-parse', 'main', 'HEAD']);
		final run: StepRun = pulled(world, []);
		Assert.equals(0, run.status);
		Assert.stringContains('local main: stays at ', run.out);
		Assert.stringContains(why, run.out);
		Assert.equals(before, CloudResultFixture.git(world.repo, ['rev-parse', 'main', 'HEAD']));
	}

	/** Changes `file` in the slice; the caller has main change it as well. */
	private static function edited(slice: SyncedSlice, file: String): Void {
		File.saveContent('${slice.tree}/$file', 'the slice\n');
		CloudResultFixture.tell(slice.tree, ['commit', '--quiet', '--all', '--amend', '--no-edit']);
	}

	/** Runs the steps from `state` on, as a session does, up to the first that is no sync step; gives their names, that one last. */
	private static function walked(slice: SyncedSlice, state: String): Array<String> {
		final states: Map<String, WorkflowState> = WorkflowStates.of(slice.engine, WORKER);
		final path: Array<String> = [];
		var at: String = state;
		while (!path.contains(at) && at.startsWith('sync_') && states[at]?.fields['type'] == 'exec') {
			path.push(at);
			at = stepped(slice, WORKER, at);
		}
		path.push(at);
		return path;
	}

	private static function calls(slice: SyncedSlice): String {
		return File.getContent('${slice.world.repo}/../calls.txt');
	}

	private static function short(slice: SyncedSlice): String {
		return CloudResultFixture.git(slice.world.repo, ['rev-parse', '--short', 'main']);
	}

	private static function inWorld(use: ReleaseStandIn -> Void): Void {
		TempDir.with(dir -> use(new ReleaseStandIn(dir)));
	}

	/** Gives `use` a worktree that holds one slice commit over the main both sides have. */
	private static function withSlice(use: SyncedSlice -> Void, ?pos: PosInfos): Void {
		WorkflowExec.withEngine(
			engine -> inWorld(world -> {
				final beside: String = Path.directory(world.repo);
				for (dir in ['${world.repo}/bin', '$beside/shims']) FileSystem.createDirectory(dir);
				final haxe: String = '$beside/shims/haxe';
				File.saveContent(haxe, '#!/bin/sh\nexit 0\n');
				CloudResultFixture.tell(beside, ['-C', world.repo, 'config', 'user.name', 'Here']);
				CloudResultFixture.tell(beside, ['-C', world.repo, 'config', 'user.email', 'here@example.invalid']);
				Command.of(['chmod', '+x', haxe]).check();
				world.commit('.gitignore', 'bin/*.js\n', 'binaries are no content');
				world.commit('.gitattributes', '*.json merge=anyparse\n', 'the driver');
				for (file in [SETTLED, LEFT]) world.commit(file, 'base\n', file);
				world.pushUnseen();
				File.saveContent('${world.repo}/bin/dev.js', DEV);
				File.saveContent('${world.repo}/bin/apq.js', APQ);
				final tree: String = '$beside/wt/$SLICE';
				world.git(['worktree', 'add', '--quiet', '-b', 'batch/hxqb-$SLICE', tree]);
				File.saveContent('$tree/slice.txt', 'the slice\n');
				CloudResultFixture.tell(tree, ['add', 'slice.txt']);
				CloudResultFixture.tell(tree, ['commit', '--quiet', '-m', 'the slice']);
				use({
					world: world,
					tree: tree,
					engine: engine,
					context: ['slice' => SLICE, 'wt' => tree],
					out: ''
				});
			}),
			pos
		);
	}

	/** Has the engine run `state` in the slice's worktree and keeps what it sets; gives the state it leads to. */
	private static function stepped(slice: SyncedSlice, workflow: String, state: String): String {
		final reply: JValue = WorkflowExec.run(slice.engine, workflow, state, {
			cwd: slice.tree,
			env: [],
			visits: [],
			context: slice.context,
			projectRoot: slice.world.repo,
			bin: '${slice.world.repo}/../shims'
		});
		slice.out = WorkflowExec.printed(reply);
		switch JValueTools.field(reply, 'context_set') {
			case JObject(entries):
				for (entry in entries) slice.context[entry.key] = JValueTools.text(entry.value) ?? '';
			case _:
		}
		return JValueTools.stringAt(reply, 'target') ?? '';
	}

	/** The states of a sync that rebases from `point`: the one before a gate first asks whether the open mutants hold it. */
	private static function throughARebase(point: String, next: String): Array<String> {
		final hold: Array<String> = point == 'sync_gate' ? ['sync_gate_hold'] : [];
		return [point, '${point}_probe'].concat(hold).concat(['${point}_run', next]);
	}

}
