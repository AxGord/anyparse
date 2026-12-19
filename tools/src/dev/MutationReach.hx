package dev;

import anyparse.core.PoolLease;
import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import anyparse.util.Compare;
import dev.MutationSchema;
import dev.Shard.ShardJob;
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

/** The fixture names that can replace a class's run, or the reason to keep the whole class. */
enum FixtureSelection {
	Fixtures(names: Array<String>);
	WholeClass(reason: String);
}

/** A method of a parsed file and the type that holds it. */
private typedef OwnedMethod = { final owner: QueryNode; final name: String; }

/**
 * The recording mode of the composed mutation build (`dev mutation-arm --reach <commit>`): the one answer to "which test
 * classes and methods call each member a commit changed". Every changed method under `src/` and `tools/src/` gets an
 * identity arm, a copy that is the method as it stands, so the composed build behaves as the commit does while each switch
 * hands its id to the suite's recorder (`testkit.ReachRecorder`). One whole-suite run of that build, dealt over shards as
 * `dev shard` deals it, its child processes included, gives the map, written as one record file per commit tree; a member
 * no switch stands for is listed as unmapped with the reason, never left out. The map feeds generated mutants only: no
 * gate or land reads it.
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

	/** The kinds of a node that holds methods: the type a member's address and name start from. */
	private static final TYPE_KINDS: Array<String> = ['ClassDecl', 'ClassForm', 'AbstractDecl', 'EnumAbstractDecl', 'InterfaceDecl'];

	/** The footer certifies that the recorder reached the end of a clean suite run. */
	private static final FIXTURE_RECORD_COMPLETE: String = '# fixture reach recording complete';

	/**
	 * Record the reach of `commit`'s changed members against `base` (its first parent when null) into `out` (a file under
	 * `.claude/backups/reach/` named by the commit's tree when null), the suite dealt over `shards()` processes. 0 once a
	 * complete record is written, whatever the suite's tests said; 1 when a shard was cut before its report (the record is
	 * written but incomplete); 2 on a refusal.
	 */
	public static function run(repo: String, commit: String, base: Null<String>, out: Null<String>, keep: Bool): Int {
		final resolved: Result = cmd('git -C $repo rev-parse --verify $commit^{commit}').run();
		if (!resolved.ok) return refuse('no commit $commit');
		final tip: String = resolved.out.trim();
		final content: Null<String> = treeOf(repo, tip);
		if (content == null) return refuse('no tree of $tip');
		final from: String = base ?? '$tip~1';
		if (treeOf(repo, from) == null) return refuse('no base commit $from');
		final dirs: TmpLifecycle = TmpLifecycle.fromEnv();
		final workroot: String = dirs.claimAfterSweep(MutationArm.WORK_PREFIX, repo);
		final tree: String = Path.join([workroot, 'tree']);
		final status: Int = try
			recordIn(repo, workroot, tree, tip, content, from, out ?? defaultOut(repo, content))
		catch (exception: Exception)
			refuse(exception.message);
		if (!keep) {
			cmd('git -C $repo worktree remove --force $tree').run();
			cmd('git -C $repo worktree prune').run();
		}
		if (!keep && status == 0) {
			final refused: Null<String> = dirs.discard(workroot, repo);
			if (refused != null) Sys.stderr().writeString('dev mutation-arm --reach: $refused\n');
		} else {
			if (keep) dirs.markKeep(workroot);
			Sys.stderr().writeString('dev mutation-arm --reach: work files kept in $workroot\n');
		}
		return status;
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
	 * part of its tests, so a switched member with no row is unmapped as `UNFINISHED`, never reported unreached.
	 */
	public static function record(
		plan: ReachPlan, placements: String, compileTime: Array<Int>, reach: Array<String>, finished: Bool, clean: Bool = false
	): Array<String> {
		final placed: Map<Int, String> = placedOf(placements);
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
		if (finished && clean) result.push(FIXTURE_RECORD_COMPLETE);
		return result;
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
	public static function recorded(repo: String, tip: String, base: String, out: Null<String>): Null<String> {
		final content: Null<String> = treeOf(repo, tip);
		if (content == null) return null;
		final file: String = out ?? defaultOut(repo, content);
		final header: String = '${headerOf(content, base)}\n';
		final kept: Null<String> = FileSystem.exists(file) ? File.getContent(file) : null;
		if (kept != null && kept.startsWith(header)) return kept;
		switch run(repo, tip, base, file, false) {
			case 0:
			case 1:
				Sys.stderr().writeString('dev mutation-arm: the reach run of $tip did not end cleanly; its map says what it left out\n');
			case _:
				return null;
		}
		final made: Null<String> = FileSystem.exists(file) ? File.getContent(file) : null;
		return made != null && made.startsWith(header) ? made : null;
	}

	/** Where `--reach` writes the map of a commit whose tree is `content` when no `--out` names a file. */
	public static function defaultOut(repo: String, content: String): String {
		return Path.join([repo, '.claude/backups/reach', '$content.tsv']);
	}

	/**
	 * The whole-suite run of the composed build in `tree`, dealt over `shards` processes as `dev shard` deals it, that records
	 * into `reachDir` with no mutant active; its transcript goes to `lines`, and `whole` learns whether every shard reached
	 * its report. No probe compile is replayed from the fixture cache: a child process that never runs records nothing.
	 */
	public static function reachJob(tree: String, reachDir: String, shards: Int, lines: Array<String>, whole: Bool -> Void): ShardJob {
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
			wholeRed: whole,
			env: [MutationSchema.ACTIVE_VAR => '', MutationSchema.REACH_VAR => reachDir]
		};
	}

	/** How many processes a reach run deals the suite over: the threads of this process's lease, as `dev shard` takes them. */
	public static function shards(): Int {
		return Shard.shardCount(null, PoolLease.threads());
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

	/** Each placed id's state out of `MutationSchemaBuild.composePlan` rows: empty when composed, else the reason it was left out. */
	private static function placedOf(placements: String): Map<Int, String> {
		final placed: Map<Int, String> = [];
		for (line in placements.split('\n')) {
			final cells: Array<String> = line.split('\t');
			final id: Null<Int> = Std.parseInt(cells[0]);
			if (id != null && cells.length >= 2) placed[id] = cells[1] == 'ok' ? '' : cells[3] ?? 'not composed';
		}
		return placed;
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
			if (child.kind == 'FnMember' && name != null && owner != null) {
				final type: QueryNode = owner;
				final method: String = name;
				out.push({ owner: type, name: method });
			}
			methodsOf(child, TYPE_KINDS.contains(child.kind) ? child : owner, out);
		}
	}

	/** Plan, build and run the suite once in a worktree of `tip` under `workroot`, then write the record to `out`. */
	private static function recordIn(
		repo: String, workroot: String, tree: String, tip: String, content: String, base: String, out: String
	): Int {
		final added: Result = cmd('git -C $repo worktree add --detach --quiet $tree $tip').run();
		if (!added.ok) return refuse('worktree of $tip failed: ${MutationSlot.oneLine(added.err + added.failure)}');
		final hxq: String = Path.join([repo, 'bin/hxq']);
		final files: Array<String> = cmd('git -C $tree diff --name-only $base $tip').run().out.split('\n').filter(f -> f.endsWith('.hx'));
		final shown: Array<String> = [ for (file in files) for (arg in ['--diff', file]) arg ];
		final report: Result = Command.of(['sh', hxq, 'changed', base].concat(shown)).at(tree).run();
		if (!report.ok) return refuse('hxq changed $base failed: ${MutationSlot.oneLine(report.err + report.failure)}');
		final meta: Result = cmd('sh $hxq meta @:build src tools/src --flat --limit 100000').at(tree).run();
		final plan: ReachPlan = plan(ChangedMembers.of(report.out), file -> {
			final path: String = Path.join([tree, file]);
			FileSystem.exists(path) ? File.getContent(path) : null;
		}, MutationArm.builtFiles(meta.out));
		final dir: String = Path.join([workroot, 'schema']);
		final reachDir: String = Path.join([dir, 'reach']);
		writePlan(plan, tree, dir, Path.join([workroot, 'original']));
		FileSystem.createDirectory(reachDir);
		final switched: Int = plan.targets.length;
		var suiteLine: String = 'not run: no method to switch';
		var finished: Bool = true;
		var clean: Bool = false;
		if (switched > 0) {
			final state: String = MutationSchemaBuild.buildIn(dir, tree);
			if (state != 'ready') return refuse('the composed build failed: see $dir');
			// the suite runs from the tree's own bin/, beside an engine built from the same tree, as a plain run does; a
			// tree whose engine does not build still runs it, its child-process fixtures failing as on a mutation track
			final testJs: String = Path.join([tree, 'bin/test.js']);
			File.copy(Path.join([dir, 'test.js']), testJs);
			final engine: Result = cmd('haxe bin/apq-js.hxml').at(tree).run();
			File.saveContent(Path.join([dir, 'engine.log']), engine.out + engine.err + engine.failure);
			// the class weights of the repository deal the shards as evenly as its own gate's run
			final weights: String = Path.join([repo, Shard.WEIGHTS]);
			if (FileSystem.exists(weights)) File.copy(weights, Path.join([tree, Shard.WEIGHTS]));
			final started: Float = Sys.time();
			final transcript: Array<String> = [];
			final count: Int = shards();
			var whole: Bool = false;
			final status: Int = Shard.run(reachJob(tree, reachDir, count, transcript, every -> whole = every));
			File.saveContent(Path.join([dir, 'suite.log']), transcript.join('\n') + '\n');
			finished = whole;
			clean = status == 0 && engine.ok;
			suiteLine = '${status == 0 ? 'passed' : 'FAILED (see $dir/suite.log)'} in ${Math.round(Sys.time() - started)}s over $count shard(s)'
				+ (finished ? '' : ', cut before its report: the record is incomplete');
		}
		final rows: Array<String> = [
			for (file in FileSystem.readDirectory(reachDir)) for (line in File.getContent(Path.join([reachDir, file])).split('\n')) line
		];
		final macroLog: String = Path.join([dir, 'macro-log']);
		final compileTime: Array<Int> = FileSystem.exists(macroLog)
			? [ for (line in File.getContent(macroLog).split('\n')) Std.parseInt(line.split('\t')[0]) ?? 0 ]
			: [];
		final lines: Array<String> = record(
			plan, readOr(Path.join([dir, MutationSchemaBuild.PLACEMENTS])), compileTime, rows, finished, clean
		);
		final header: Array<String> = [
			headerOf(content, base),
			'# recorded at $tip: $switched method(s) switched; suite $suiteLine'
		];
		FileSystem.createDirectory(Path.directory(out));
		File.saveContent(out, header.concat(lines).map(line -> '$line\n').join(''));
		Sys.println(
			'reach: $out: $switched method(s) switched, '
			+ '${lines.filter(l -> l.startsWith('unmapped\t')).length} unmapped row(s); suite $suiteLine'
		);
		return finished ? 0 : 1;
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

	private static function refuse(why: String): Int {
		Sys.stderr().writeString('dev mutation-arm --reach: $why\n');
		return 2;
	}

	private static function headerOf(content: String, base: String): String {
		return '# mutation reach of tree $content against $base';
	}

}
