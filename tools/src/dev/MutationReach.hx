package dev;

import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.MemberKinds;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import anyparse.util.Compare;
import dev.MutationSchema;
import dev.Shard.ShardJob;
import dev.Shard.ShardRun;
import dev.SuiteImpact.SuiteScope;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;
import devkit.TmpLifecycle;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;
using anyparse.util.Groups;

/** One changed method the recording build switches: its plan id, its arm-style name `<type>.<method>`, its file and address. */
typedef ReachTarget = {
	final id: Int;
	final member: String;
	final file: String;
	final select: String;
}

/** A commit's changed members before the build: the methods to switch, and each member no switch can stand for. */
typedef ReachPlan = {

	final targets: Array<ReachTarget>;

	/** `<member>\t<reason>` per member left out. */
	final unmapped: Array<String>;

}

/** One member as a reach map records it: the tests that call it, and why it was left out. */
typedef MemberReach = {

	/** The test classes that call it; `(load)` when only loading a module does. */
	final classes: Array<String>;

	/** Each `<class>.<method>` test that calls it. */
	final tests: Array<String>;

	/** The reasons the map gives for leaving it out; empty when it was recorded. */
	final unmapped: Array<String>;

	/** Per-class fixture names, empty for an ambiguous class and absent for an unverified recording. */
	var ?fixturesByClass: Map<String, Array<String>>;

}

/** The text of a reach map, and the seconds the processes of its recording ran (`ReachMade.ran`): none for a map that was kept. */
typedef ReachMap = { final text: String; final ran: Float; }

/** The status of a recording, and the seconds its processes ran: the wall of its compiles and what its suite's shards took together. */
private typedef ReachMade = { final status: Int; final ran: Float; }

/** The fixture names that can replace a class's run, or the reason to keep the whole class. */
enum FixtureSelection {
	Fixtures(names: Array<String>);
	WholeClass(reason: String);
}

/** A method of a parsed file and the type that holds it. */
private typedef OwnedMethod = { final owner: QueryNode; final name: String; }

/** What the suite of a recording came to: its reading for the map's header, whether every shard reported, whether all was green. */
private typedef ReachSuite = {

	final line: String;

	/** Whether a suite ran at all: when none did, no test could call a switched method. */
	final started: Bool;

	final finished: Bool;
	final clean: Bool;
	final red: Array<String>;
	final ran: Float;

}

/**
 * The recording mode of the composed mutation build (`dev mutation-arm --reach <commit>`): the one answer to "which test
 * classes and methods call each member a commit changed". Every changed method under `src/` and `tools/src/` gets an
 * identity arm, a copy that is the method as it stands, so the composed build behaves as the commit does while each switch
 * hands its id to the suite's recorder (`testkit.ReachRecorder`). One run of that build over the commit's own sources, of
 * the classes the change can reach (`classesOf`), dealt over shards as `dev shard` deals them, its child processes
 * included, gives the map, written as one record file per commit tree; a member no switch stands for is listed as unmapped
 * with the reason, never left out. The map feeds generated mutants only: no gate or land reads it.
 */
@:nullSafety(Strict) final class MutationReach {

	public static final OUTSIDE: String = 'outside src/ and tools/src/: no composed build switches it';
	public static final MACRO_CODE: String = 'macro code (src/anyparse/macro or a @:build file): built per arm, never composed';
	public static final NOT_A_METHOD: String = 'no method of that name at the commit: a field, an enum constructor or a removed member';
	public static final DROPPED: String = 'left out of the composed build: its copy broke the compile';
	public static final COMPILE_TIME: String = 'also runs at compile time, where a test reaches it through a build that no switch records';
	public static final UNFINISHED: String = 'the suite did not reach its report: a test that would call it may never have run';

	/** The roots whose methods a composed build can switch. */
	private static final CODE_ROOTS: Array<String> = ['src/', 'tools/src/'];

	/** The footer certifies that the recorder reached the end of a clean suite run. */
	private static final FIXTURE_RECORD_COMPLETE: String = '# fixture reach recording complete';

	/** The footer of a recording whose every shard reported but that was red, in the tests its `RED_ROW` lines name and nothing else. */
	private static final RECORD_RED: String = '# reach recording ended, red in the tests named above';

	/** The first cell of a line naming a red test; a comment to `readMap`, for it is no member. */
	private static final RED_ROW: String = '# red';

	/** The footer of a recording that ran no suite, since no test could reach the change: whole, and no certificate of a fixture. */
	private static final RECORD_UNRUN: String = '# reach recording ended, no suite to run';

	/**
	 * Record the reach of `commit`'s changed members against `base` (its first parent when null) into `out` (a file under
	 * `.claude/backups/reach/` named by the commit's tree when null), the suite dealt over `MutationLease.shards` processes. 0 once a
	 * complete record is written, whatever the suite's tests said (a red one is named in the `reach:` line, its transcript in
	 * `logOf`); 1 when a shard was cut before its report (the record is written but incomplete); 2 on a refusal. `sign` is shown
	 * each test the suite starts.
	 */
	public static function run(repo: String, commit: String, base: Null<String>, out: Null<String>, keep: Bool, ?sign: BranchSign): Int {
		return made(repo, commit, base, out, keep, sign).status;
	}

	/**
	 * The methods to switch for `changed` (`ChangedMembers.of`: a file's changed member names, or null for all of them),
	 * each file read through `sourceOf` (null when the commit has none) and `built` the files a `@:build` macro reads.
	 * Every method of a changed name is a target, in each type that declares one; ids count from 1 in file order.
	 */
	public static function plan(
		changed: Map<String, Null<Array<String>>>, sourceOf: String -> Null<String>, built: Array<String>
	): ReachPlan {
		final reach: ReachPlan = { targets: [], unmapped: [] };
		final files: Array<String> = [ for (file in changed.keys()) file ];
		files.sort(Compare.compareString);
		for (file in files) {
			final names: Null<Array<String>> = changed[file];
			if (names == null || names.length > 0) planFile(reach, file, names, sourceOf(file), built);
		}
		return reach;
	}

	/**
	 * The record's rows for `plan` once the build placed it (`placements`, the `MutationSchemaBuild.composePlan` rows of its last round),
	 * `compileTime` the ids a switch reported at compile time, and `reach` the recorder's `<id>\t<Class>.<method>` lines of
	 * every suite process: `reach\t<member>\t<class>\t<methods>` per member and test class, `unreached\t<member>` for a
	 * switched member no test called, `unmapped\t<member>\t<reason>` for the rest. A suite that did not `finish` recorded only
	 * part of its tests, so a switched member with no row is unmapped as `UNFINISHED`, never reported unreached. One that did, and
	 * was red in the tests `red`, names them for `redOf`.
	 */
	public static function record(
		plan: ReachPlan, placements: String, compileTime: Array<Int>, reach: Array<String>, finished: Bool, clean: Bool = false,
		?red: Array<String>
	): Array<String> {
		final placed: Map<Int, String> = MutationSchemaBuild.placedOf(placements);
		final tests: Map<Int, Map<String, Array<String>>> = testsOf(reach);
		final rows: Array<String> = [];
		final unmapped: Array<String> = [];
		for (target in plan.targets) {
			final why: String = placed[target.id] ?? DROPPED;
			if (why != '') {
				unmapped.push('unmapped\t${target.member}\t$why');
				continue;
			}
			if (compileTime.contains(target.id)) unmapped.push('unmapped\t${target.member}\t$COMPILE_TIME');
			final byClass: Null<Map<String, Array<String>>> = tests[target.id];
			if (byClass == null && !finished) {
				unmapped.push('unmapped\t${target.member}\t$UNFINISHED');
				continue;
			}
			if (byClass == null) {
				rows.push('unreached\t${target.member}');
				continue;
			}
			final classes: Array<String> = [ for (cls in byClass.keys()) cls ];
			classes.sort(Compare.compareString);
			for (cls in classes) {
				final methods: Array<String> = byClass[cls] ?? [];
				methods.sort(Compare.compareString);
				rows.push('reach\t${target.member}\t$cls\t${methods.join(' ')}');
			}
		}
		final result: Array<String> = rows.concat(unmapped).concat(plan.unmapped.map(u -> 'unmapped\t$u'));
		final failing: Array<String> = red ?? [];
		if (finished && clean) {
			result.push(FIXTURE_RECORD_COMPLETE);
		} else if (finished && failing.length > 0) {
			for (test in failing) result.push('$RED_ROW\t$test');
			result.push(RECORD_RED);
		}
		return result;
	}

	/**
	 * The tests that were red in the recording a reach map's `text` holds, none for a green one or one that had no suite to run. A red test
	 * may have stopped before it called a member, so the map says nothing of what it would have reached. Null when the recording was cut
	 * or red beyond them.
	 */
	public static function redOf(text: String): Null<Array<String>> {
		final lines: Array<String> = text.rtrim().split('\n');
		return switch lines[lines.length - 1] {
			case FIXTURE_RECORD_COMPLETE, RECORD_UNRUN: [];
			case RECORD_RED: [ for (line in lines) {
				final cells: Array<String> = line.split('\t');
				if (cells[0] == RED_ROW) cells[1];
			} ];
			case _: null;
		}
	}

	/** The module path of a source file under one of the project's roots: `src/a/B.hx` is `a.B`. */
	public static function moduleOf(file: String): String {
		final root: Null<String> = CODE_ROOTS.concat(['test/']).find(r -> file.startsWith(r));
		final relative: String = root == null ? file : file.substr(root.length);
		return (relative.endsWith('.hx') ? relative.substr(0, relative.length - '.hx'.length) : relative).split('/').join('.');
	}

	/** The tree of `commit` in `repo`, the key its reach map is kept under; null when it names no commit there. */
	public static function treeOf(repo: String, commit: String): Null<String> {
		final tree: Result = cmd('git -C $repo rev-parse --verify --quiet $commit^{tree}').run();
		return tree.ok ? tree.out.trim() : null;
	}

	/** Each member a reach map's `text` names, by its `<type>.<method>` name. */
	public static function readMap(text: String): Map<String, MemberReach> {
		final map: Map<String, MemberReach> = [];
		final complete: Bool = text.rtrim().endsWith('\n$FIXTURE_RECORD_COMPLETE');
		for (line in text.split('\n')) {
			final cells: Array<String> = line.split('\t');
			if (cells.length < 2 || line.startsWith('#')) continue;
			final at: MemberReach = map[cells[1]] ?? { classes: [], tests: [], unmapped: [] };
			if (complete && at.fixturesByClass == null) at.fixturesByClass = [];
			map[cells[1]] = at;
			switch cells[0] {
				case 'reach' if (cells.length > 3):
					final cls: String = cells[2];
					at.classes.pushUnique(cls);
					final methods: Array<String> = cells[3].split(' ');
					final fixtures: Array<String> = [ for (method in methods) if (method != '' && !method.startsWith('(')) '$cls.$method' ];
					for (fixture in fixtures) at.tests.push(fixture);
					final byClass: Null<Map<String, Array<String>>> = at.fixturesByClass;
					if (byClass == null) continue;
					final seen: Null<Array<String>> = byClass[cls];
					if (fixtures.length != methods.length) {
						byClass[cls] = [];
					} else if (seen == null || seen.length > 0) {
						final names: Array<String> = seen ?? [];
						names.pushAllUnique(fixtures);
						byClass[cls] = names;
					}
				case 'unmapped':
					at.unmapped.push(cells[2] ?? '');
				case _:
			}
		}
		return map;
	}

	/**
	 * The reach map of commit `tip` against commit `base` at `out` (the file of `tip`'s tree when null): the record already
	 * there when its header names the same tree and base, else one recorded now; null when the recording was refused. The
	 * key is the whole tree, not the commit, since an amend that leaves every file as it was changes nothing a test can read.
	 */
	public static function recorded(repo: String, tip: String, base: String, out: Null<String>, ?sign: BranchSign): Null<ReachMap> {
		final content: Null<String> = treeOf(repo, tip);
		if (content == null) return null;
		final file: String = out ?? defaultOut(repo, content);
		final header: String = '${headerOf(content, base)}\n';
		final kept: Null<String> = FileSystem.exists(file) ? File.getContent(file) : null;
		if (kept != null && kept.startsWith(header)) return { text: kept, ran: 0 };
		final recording: ReachMade = made(repo, tip, base, file, false, sign);
		switch recording.status {
			case 0:
			case 1:
				Sys.stderr().writeString('dev mutation-arm: the reach run of $tip did not end cleanly; its map says what it left out\n');
			case _:
				return null;
		}
		final written: Null<String> = FileSystem.exists(file) ? File.getContent(file) : null;
		return written != null && written.startsWith(header) ? { text: written, ran: recording.ran } : null;
	}

	/** Where `--reach` writes the map of a commit whose tree is `content` when no `--out` names a file. */
	public static function defaultOut(repo: String, content: String): String {
		return Path.join([repo, '.claude/backups/reach', '$content.tsv']);
	}

	/**
	 * The run of the composed build in `tree` that records into `reachDir` with no mutant active: the classes `only`, every one
	 * when null, dealt over `shards` processes as `dev shard` deals them. Its transcript goes to `lines`, the red tests to
	 * `failing`, and `whole` learns whether every shard reached its report. No probe compile is replayed from the fixture
	 * cache: a replay answers in place of the start of the process, so the methods of `anyparse.proc.ProcessSpawn` that start
	 * one would go uncredited.
	 */
	public static function reachJob(
		tree: String, reachDir: String, shards: Int, only: Null<Array<String>>, lines: Array<String>, failing: Array<String> -> Void,
		whole: Bool -> Void
	): ShardJob {
		return {
			repo: tree,
			testJs: Path.join([tree, 'bin/test.js']),
			shards: shards,
			verify: false,
			expect: null,
			planOnly: false,
			keep: false,
			timings: null,
			fixtureCache: null,
			print: lines.push,
			warn: lines.push,
			failing: failing,
			wholeRed: whole,
			only: only,
			env: [
				'APQ_BIN' => Path.join([tree, 'bin/apq.js']),
				MutationSchema.ACTIVE_VAR => '',
				MutationSchema.REACH_VAR => reachDir
			]
		};
	}

	/**
	 * Narrow a selected class only with verified fixture contexts. Account for state shared with omitted fixtures under mutation.
	 * Verify that the member cannot run before the recorder is installed and that
	 * subprocess hits are complete and attributed to their originating fixture.
	 */
	public static function fixturesOf(reach: Null<MemberReach>, cls: String, verifiedContexts: Bool = false): FixtureSelection {
		final byClass: Null<Map<String, Array<String>>> = reach?.fixturesByClass;
		if (reach == null || byClass == null) return WholeClass('the fixture recording is incomplete or unverified');
		if (reach.unmapped.length > 0) return WholeClass(reach.unmapped.join('; '));
		if (reach.classes.exists(name -> name.startsWith('('))) return WholeClass('the member runs outside fixture and class contexts');
		final names: Null<Array<String>> = byClass[cls];
		return if (names == null || names.length == 0)
			WholeClass('the class reach is not attributable to named fixtures')
		else if (verifiedContexts)
			Fixtures(names.copy())
		else
			WholeClass('fixture independence and subprocess attribution are unverified');
	}

	/**
	 * The classes a recording of a change of `scope` runs, or null for every one. Only a selection proves that no class outside
	 * it reaches the change: a trimmed scope leaves out tooling classes, which may still call a changed method.
	 */
	public static function classesOf(scope: SuiteScope): Null<Array<String>> {
		return switch scope {
			case Selected(classes): classes;
			case WholeSuite(_), Trimmed(_, _, _): null;
		}
	}

	/** Where a red recording keeps its transcript: beside the map `out`, which lives as long; a run that is not red leaves none there. */
	public static function logOf(out: String): String {
		return '${Path.withoutExtension(out)}.suite.log';
	}

	/** Where a recording leaves what each class it ran took (`ShardPlan.parseWeights`): beside the map `out`. */
	public static function timesOf(out: String): String {
		return '${Path.withoutExtension(out)}.class-times';
	}

	/** What each class took in the recording kept for the tree of `tip`, as text; empty when none was kept. */
	public static function recordedTimes(repo: String, tip: String): String {
		final content: Null<String> = treeOf(repo, tip);
		return content == null ? '' : readOr(timesOf(defaultOut(repo, content)));
	}

	/** What `run` does, answered with the seconds the recording's processes ran. */
	private static function made(
		repo: String, commit: String, base: Null<String>, out: Null<String>, keep: Bool, sign: Null<BranchSign>
	): ReachMade {
		final resolved: Result = cmd('git -C $repo rev-parse --verify $commit^{commit}').run();
		if (!resolved.ok) return refused('no commit $commit');
		final tip: String = resolved.out.trim();
		final content: Null<String> = treeOf(repo, tip);
		if (content == null) return refused('no tree of $tip');
		final from: String = base ?? '$tip~1';
		if (treeOf(repo, from) == null) return refused('no base commit $from');
		final dirs: TmpLifecycle = TmpLifecycle.fromEnv();
		final workroot: String = dirs.claimAfterSweep(MutationArm.WORK_PREFIX, repo);
		final tree: String = Path.join([workroot, 'tree']);
		final recording: ReachMade = try
			recordIn(repo, workroot, tip, content, from, out ?? defaultOut(repo, content), sign)
		catch (exception: Exception)
			refused(exception.message);
		if (!keep) {
			cmd('git -C $repo worktree remove --force $tree').run();
			cmd('git -C $repo worktree prune').run();
		}
		if (!keep && recording.status == 0) {
			final left: Null<String> = dirs.discard(workroot, repo);
			if (left != null) Sys.stderr().writeString('dev mutation-arm --reach: $left\n');
		} else {
			if (keep) dirs.markKeep(workroot);
			Sys.stderr().writeString('dev mutation-arm --reach: work files kept in $workroot\n');
		}
		return recording;
	}

	/** Add to `reach` the methods of `file` named in `names` (every method when null), or why each cannot be switched. */
	private static function planFile(
		reach: ReachPlan, file: String, names: Null<Array<String>>, source: Null<String>, built: Array<String>
	): Void {
		final module: String = moduleOf(file);
		final tree: Null<QueryNode> = source == null ? null : ParseGate.parseOrNull(new HaxeQueryPlugin(), source);
		if (tree == null) {
			reach.unmapped.push('$module\t${source == null ? 'no such file at the commit' : 'the file does not parse'}');
			return;
		}
		final methods: Array<OwnedMethod> = [];
		methodsOf(tree, null, methods);
		final wanted: Array<String> = [];
		for (name in names ?? methods.map(m -> m.name)) wanted.pushUnique(name);
		final refusal: Null<String> = refusalOf(file, built);
		for (name in wanted) {
			final owned: Array<OwnedMethod> = methods.filter(m -> m.name == name);
			if (owned.length == 0) reach.unmapped.push('$module.$name\t$NOT_A_METHOD');
			for (method in owned) {
				final member: String = memberOf(module, method.owner.name ?? '', name);
				final select: String = '${method.owner.kind}:${method.owner.name ?? ''} >> FnMember:$name';
				if (refusal != null)
					reach.unmapped.push('$member\t$refusal');
				else if (!reach.targets.exists(t -> t.file == file && t.select == select))
					reach.targets.push({
						id: reach.targets.length + 1,
						member: member,
						file: file,
						select: select
					});
			}
		}
	}

	/** Why no method of `file` can be switched, or null when every one may be. */
	private static function refusalOf(file: String, built: Array<String>): Null<String> {
		return if (!CODE_ROOTS.exists(root -> file.startsWith(root)))
			OUTSIDE
		else if (MutationArm.composable(file, built))
			null
		else
			MACRO_CODE;
	}

	/** The recorder's lines grouped by id, then by test class, each class with the methods that called it. */
	private static function testsOf(reach: Array<String>): Map<Int, Map<String, Array<String>>> {
		final tests: Map<Int, Map<String, Array<String>>> = [];
		for (line in reach) {
			final tab: Int = line.indexOf('\t');
			final id: Null<Int> = tab < 0 ? null : Std.parseInt(line.substr(0, tab));
			if (id == null) continue;
			final test: String = line.substr(tab + 1);
			final dot: Int = test.lastIndexOf('.');
			final cls: String = dot < 0 ? test : test.substr(0, dot);
			final methods: Map<String, Array<String>> = tests[id] ?? [];
			tests[id] = methods;
			final seen: Array<String> = methods[cls] ?? [];
			methods[cls] = seen;
			seen.pushUnique(dot < 0 ? '' : test.substr(dot + 1));
		}
		return tests;
	}

	/** The arm-style name of method `name` of type `owner` in `module`: the module's own type is the module path. */
	private static function memberOf(module: String, owner: String, name: String): String {
		return module.split('.').pop() == owner ? '$module.$name' : '$module.$owner.$name';
	}

	/** Every method under `node`, with the innermost type around it; a method outside any type is none. */
	private static function methodsOf(node: QueryNode, owner: Null<QueryNode>, out: Array<OwnedMethod>): Void {
		for (child in node.children) {
			final name: Null<String> = child.name;
			if (MemberKinds.isMethodKind(child.kind) && name != null && owner != null)
				out.push({ owner: (owner: QueryNode), name: (name: String) });
			methodsOf(child, MemberKinds.isMethodHostKind(child.kind) ? child : owner, out);
		}
	}

	/** Plan, build and run the suite once in a worktree of `tip` under `workroot`, then write the record to `out`. */
	private static function recordIn(
		repo: String, workroot: String, tip: String, content: String, base: String, out: String, sign: Null<BranchSign>
	): ReachMade {
		final tree: String = Path.join([workroot, 'tree']);
		final added: Result = cmd('git -C $repo worktree add --detach --quiet $tree $tip').run();
		if (!added.ok) return refused('worktree of $tip failed: ${MutationSlot.oneLine(added.err + added.failure)}');
		final files: Array<String> = cmd('git -C $tree diff --name-only $base $tip').run().out.split('\n').filter(f -> f.endsWith('.hx'));
		final shown: Array<String> = [ for (file in files) for (arg in ['--diff', file]) arg ];
		final report: Result = Command.of(LauncherEnv.haxeCall(repo, ['changed', base].concat(shown))).at(tree).run();
		if (!report.ok) return refused('apq changed $base failed: ${MutationSlot.oneLine(report.err + report.failure)}');
		final meta: Result = Command.of(LauncherEnv.haxeCall(repo, ['meta', '@:build', 'src', 'tools/src', '--flat', '--limit', '100000']))
			.at(tree)
			.run();
		final plan: ReachPlan = plan(ChangedMembers.of(report.out), file -> {
			final path: String = Path.join([tree, file]);
			FileSystem.exists(path) ? File.getContent(path) : null;
		}, MutationArm.builtFiles(meta.out));
		final dir: String = Path.join([workroot, 'schema']);
		final reachDir: String = Path.join([dir, 'reach']);
		writePlan(plan, tree, dir, Path.join([workroot, 'original']));
		FileSystem.createDirectory(reachDir);
		final switched: Int = plan.targets.length;
		// what an earlier run left beside the map says nothing about this one
		for (stale in [logOf(out), timesOf(out)]) if (FileSystem.exists(stale)) FileSystem.deleteFile(stale);
		final suite: ReachSuite = switched == 0 ? unrun('no method to switch') : suiteOf(repo, tree, base, dir, reachDir, out, sign);
		final rows: Array<String> = [
			for (file in FileSystem.readDirectory(reachDir)) for (line in File.getContent(Path.join([reachDir, file])).split('\n')) line
		];
		final macroLog: String = Path.join([dir, 'macro-log']);
		final compileTime: Array<Int> = FileSystem.exists(macroLog)
			? [ for (line in File.getContent(macroLog).split('\n')) Std.parseInt(line.split('\t')[0]) ?? 0 ]
			: [];
		final lines: Array<String> = record(
			plan, readOr(Path.join([dir, MutationSchemaBuild.PLACEMENTS])), compileTime, rows, suite.finished, suite.clean, suite.red
		);
		if (!suite.started) lines.push(RECORD_UNRUN);
		final header: Array<String> = [
			headerOf(content, base),
			'# recorded at $tip: $switched method(s) switched; suite ${suite.line}'
		];
		FileSystem.createDirectory(Path.directory(out));
		File.saveContent(out, header.concat(lines).map(line -> '$line\n').join(''));
		Sys.println(
			'reach: $out: $switched method(s) switched, '
			+ '${lines.filter(l -> l.startsWith('unmapped\t')).length} unmapped row(s); suite ${suite.line}'
		);
		return { status: suite.finished ? 0 : 1, ran: suite.ran };
	}

	/**
	 * Write the build's `plan` and `names` into `dir`: one identity arm per target, its "mutated" file a copy under
	 * `originals` of the file as the commit has it, so each copy is the method itself.
	 */
	private static function writePlan(plan: ReachPlan, tree: String, dir: String, originals: String): Void {
		for (d in [dir, originals]) FileSystem.createDirectory(d);
		final copies: Map<String, String> = [];
		for (target in plan.targets) if (!copies.exists(target.file)) {
			final copy: String = Path.join([originals, '${copies.count()}.hx']);
			File.copy(Path.join([tree, target.file]), copy);
			copies[target.file] = copy;
		}
		final rows: Array<String> = plan.targets.map(t -> '${t.id}\t${t.file}\t${t.select}\t${copies[t.file] ?? ''}\n');
		File.saveContent(Path.join([dir, MutationSchemaBuild.PLAN]), rows.join(''));
		File.saveContent(Path.join([dir, 'names']), plan.targets.map(t -> '${t.id} ${t.member}\n').join(''));
	}

	private static function readOr(file: String): String {
		return FileSystem.exists(file) ? File.getContent(file) : '';
	}

	private static function refused(why: String): ReachMade {
		Sys.stderr().writeString('dev mutation-arm --reach: $why\n');
		return { status: 2, ran: 0 };
	}

	private static function headerOf(content: String, base: String): String {
		return '# mutation reach of tree $content against $base';
	}

	/**
	 * Build the plan in `dir` composed into `tree`, a fresh checkout, and run the classes a change since `base` can reach
	 * against it, their rows in `reachDir` and what each class took in `timesOf(out)`; a red run leaves its transcript in
	 * `logOf(out)`. Throws when the build fails.
	 */
	private static function suiteOf(
		repo: String, tree: String, base: String, dir: String, reachDir: String, out: String, sign: Null<BranchSign>
	): ReachSuite {
		// asked before the build writes its switches into the tree, where they would read as part of the change
		final only: Null<Array<String>> = classesOf(SuiteImpact.ofTree(tree, base));
		final lease: MutationLease = MutationLease.ofEnvironment(repo);
		final building: Float = Sys.time();
		if (!MutationSchemaBuild.buildIn(dir, tree, lease.build).ready) throw new Exception('the composed build failed: see $dir');
		if (only != null && only.length == 0) return unrun('no test class depends on the change', Sys.time() - building);
		// only test.js holds the switches: a test that reads a source as text judges the commit's own
		final plain: Result = cmd('git -C $tree checkout -q -- .').run();
		if (!plain.ok) throw new Exception('the composed tree was not put back: ${MutationSlot.oneLine(plain.err + plain.failure)}');
		// the suite runs from the tree's own bin/, beside an engine built from the same tree, as a plain run does; a tree whose
		// engine does not build still runs it, its child-process fixtures failing as on a mutation track
		File.copy(Path.join([dir, 'test.js']), Path.join([tree, 'bin/test.js']));
		final engine: Result = lease.build(cmd('haxe bin/apq-js.hxml').at(tree)).run();
		final engineLog: String = engine.out + engine.err + engine.failure;
		File.saveContent(Path.join([dir, 'engine.log']), engineLog);
		// the class weights of the repository deal the shards as evenly as its own gate's run
		final weights: String = Path.join([repo, Shard.WEIGHTS]);
		if (FileSystem.exists(weights)) File.copy(weights, Path.join([tree, Shard.WEIGHTS]));
		final started: Float = Sys.time();
		final transcript: Array<String> = [];
		final count: Int = lease.shards();
		var finished: Bool = false;
		var red: Array<String> = [];
		final job: ShardJob = reachJob(tree, reachDir, count, only, transcript, names -> red = names, whole -> finished = whole);
		job.timings = timesOf(out);
		job.sign = sign;
		job.lease = lease.shard;
		FileSystem.createDirectory(Path.directory(out));
		final ended: ShardRun = Shard.run(job);
		final status: Int = ended.status;
		final log: String = logOf(out);
		if (status != 0) {
			final said: Array<String> = transcript.concat(red.map(name -> 'red: $name'));
			if (!engine.ok) said.push('the engine did not build:\n$engineLog');
			File.saveContent(log, said.join('\n') + '\n');
		}
		final why: Null<String> = ended.signalled ?? (red.length == 0 ? null : Shard.failingLine(red));
		final verdict: String = status == 0 ? 'passed' : 'FAILED (${why == null ? '' : '$why; '}see $log)';
		final ran: String = only == null ? 'every class' : 'the ${only.length} class(es) the change reaches';
		return {
			line: '$verdict in ${Math.round(Sys.time() - started)}s over $count shard(s), $ran'
				+ (finished ? '' : ', cut before its report: the record is incomplete'),
			started: true,
			finished: finished,
			clean: status == 0 && engine.ok,
			// without an engine the tests that start one are red for that, and say nothing of the members they reach
			red: engine.ok ? red : [],
			ran: started - building + ShardPlan.secondsOf(readOr(timesOf(out)))
		};
	}

	/** A suite not run, for `why`: its record is whole, since no test could call a switched method, and certifies no fixture. */
	private static function unrun(why: String, ran: Float = 0): ReachSuite {
		return {
			line: 'not run: $why',
			started: false,
			finished: true,
			clean: false,
			red: [],
			ran: ran
		};
	}

}
