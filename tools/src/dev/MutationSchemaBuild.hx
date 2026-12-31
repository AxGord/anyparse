package dev;

import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.GrammarPlugin;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import anyparse.query.SourceText;
import anyparse.query.StatementEnd;
import anyparse.runtime.LineIndex;
import anyparse.runtime.Span;
import anyparse.util.Compare;
import dev.MutationSchema.SchemaArm;
import dev.MutationSchema.SchemaFile;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using anyparse.util.Groups;
using Lambda;
using StringTools;

/** One composed arm of the build: where its copy and its dispatch line went, and the type that holds them. */
typedef Placement = {
	var id: Int;
	var file: String;
	var dispatch: Int;
	var from: Int;
	var to: Int;
	var owner: String;
}

/** Why the composed build holds no copy of an arm. */
enum CopyLoss {

	/** The arm's own cut does not compile: what the compiler said inside its copy. */
	NotCompiled(message: String);

	/** The cut may well compile, but no composed copy stands for it, and why. */
	NoForm(why: String);

}

/** An arm a failed compile names, and why it loses its copy. */
typedef Culprit = { final id: Int; final loss: CopyLoss; }

/** A composed build's end: whether it stands for the arms it holds a copy of, and why each other arm of its plan lost its own. */
typedef ComposedBuild = { final ready: Bool; final losses: Map<Int, CopyLoss>; }

/**
 * The composed build of a `dev mutation-arm` run (`--schema-build <dir> <base>`, run in the background): every planned
 * arm's copy composed into one tree by `composePlan` and compiled ONCE, so such an arm costs a suite run and no
 * build. What may not be composed, and why, is `docs/testing.md` § "Mutation runs: killer-first, batched render,
 * schemata". The answer is `<dir>/state` (`ready` | `failed`) and, when ready, `<dir>/map` (`<arm> <id>` per arm the
 * build stands for); `MutationSlot` waits on it. `build` is the one answer to "why does the composed build hold no copy of an arm".
 */
@:nullSafety(Strict) final class MutationSchemaBuild {

	/** The composed build's files: what `composePlan` placed, and the arms it is asked to compose. */
	public static final PLACEMENTS: String = 'placements';

	public static final PLAN: String = 'plan';

	/** Builds tried, each leaving out the arms the last one's errors named, unless `APQ_MUTATION_SCHEMA_ROUNDS` says otherwise. */
	private static inline final ROUNDS: Int = 6;

	/** How many times one round re-checks the embedded modules after leaving culprits out. */
	private static inline final CHECKS: Int = 20;

	/** The state of a build that could not stand for any arm: every arm is built per arm. */
	private static inline final FAILED: String = 'failed';

	/** The probe main the embedded modules are typed in the macro context under. */
	private static final PROBE: String = 'class AnyparseSchemaCheck {\n\tstatic function main() {}\n}\n';

	/** The class paths a composed arm's file lives under, the suite build's own (`test-js-common.hxml`). */
	private static final CLASS_PATHS: Array<String> = ['src', 'tools/src'];

	/** The state of a build that stands for every arm its `map` names. */
	private static final READY: String = 'ready';

	/** Why an arm whose switch the build itself ran has no copy to run. */
	private static final COMPILE_TIME: String = 'the build itself calls its member, so the cut could change what was compiled';

	/** `build` as the command the arm sweep starts in the background; always answers 0 (the state file is the answer). */
	public static function run(repo: String, dir: String, base: String): Int {
		if (!build(repo, dir, base).ready) Sys.println('the composed build failed: every arm builds its own');
		return 0;
	}

	/**
	 * The arms a failed compile's `log` names, out of the composed build's `placements` (`<id>\tok\t<file>\t<dispatch
	 * line>\t<copy from>\t<copy to>\t<owner>` per composed arm), in the order placed. An error inside an arm's copy is that arm's
	 * own; one on its dispatch line, which every arm of the method shares, or anywhere else in a composed file, which names
	 * every arm of that file, says nothing about a cut.
	 */
	public static function culprits(placements: String, log: String): Array<Culprit> {
		final placed: Array<Placement> = parsePlacements(placements);
		final losses: Map<Int, CopyLoss> = [];
		for (error in BuildFailure.errorsAt(log)) {
			final file: String = Path.normalize(error.file);
			final row: Int = Std.parseInt(error.line) ?? 0;
			final own: Array<Placement> = placed.filter(p -> p.file == file);
			final copies: Array<Placement> = own.filter(p -> inCopy(p, row));
			for (p in copies) switch losses[p.id] {
				case NotCompiled(_):
				case _:
					losses[p.id] = NotCompiled(error.text);
			}
			if (copies.length > 0) continue;
			final switched: Array<Placement> = own.filter(p -> row == p.dispatch);
			final where: String = switched.length > 0 ? 'the switch line of its member' : 'line $row of its file, outside every copy,';
			for (p in (switched.length > 0 ? switched : own)) if (!losses.exists(p.id))
				losses[p.id] = NoForm('$where does not compile in the composed build: ${error.text}');
		}
		return [ for (p in placed) {
			final lost: Null<CopyLoss> = losses[p.id];
			if (lost != null) {
				final loss: CopyLoss = lost;
				{ id: p.id, loss: loss };
			}
		} ];
	}

	/**
	 * The arms of `placements` whose copy, in the files composed under `tree`, holds a statement that must close on a token of
	 * its own and does not (`StatementEnd.open`): the cut's own error, which the grammar reads and the compiler refuses. A file
	 * whose own code, which compiles, reads as open somewhere names none.
	 */
	public static function openCopies(tree: String, placements: String): Array<Culprit> {
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final files: Map<String, Array<Placement>> = [];
		for (placed in parsePlacements(placements)) files.push(placed.file, placed);
		final found: Array<Culprit> = [];
		for (file => copies in files) {
			final source: String = File.getContent(inTree(tree, file));
			final root: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
			if (root == null) continue;
			final ends: StatementEnd = new StatementEnd(source, plugin);
			final index: LineIndex = new LineIndex(source);
			final lines: Array<Int> = [ for (statement in ends.open(root)) {
				final span: Null<Span> = statement.span;
				if (span != null) index.lineColAt(span.from).line;
			} ];
			if (lines.exists(line -> !copies.exists(copy -> inCopy(copy, line)))) continue;
			for (copy in copies) if (lines.exists(line -> inCopy(copy, line)))
				found.push({ id: copy.id, loss: NotCompiled('Missing ${ends.terminator}') });
		}
		return found;
	}

	/**
	 * The ids of the plan's arms (`<id>\t<file>\t<kind>:<method>\t…` per row) whose dispatch line, as
	 * `composePlan` spliced it, occurs verbatim in the compiled `output`: an arm whose source the build EMBEDS as
	 * text, which a child compiler re-compiles under the suite. Compiled code spells the call differently, so only
	 * embedded source carries it. Sorted.
	 */
	public static function embedded(plan: String, output: String): Array<Int> {
		final want: Map<String, Int> = [];
		for (line in plan.split('\n')) {
			final cells: Array<String> = line.split('\t');
			if (cells.length < 3) continue;
			final id: String = cells[0];
			final colon: Int = cells[2].indexOf(':');
			want['(__mutOn($id)) return __mut${id}_${cells[2].substr(colon + 1)}('] = Std.parseInt(id) ?? 0;
		}
		final out: Array<Int> = [];
		final dispatch: EReg = ~/\(__mutOn\([0-9]+\)\) return __mut[0-9]+_[A-Za-z0-9_]+\(/g;
		var from: Int = 0;
		while (dispatch.matchSub(output, from)) {
			final id: Null<Int> = want[dispatch.matched(0)];
			if (id != null && !out.contains(id)) out.push(id);
			final pos: { pos: Int, len: Int } = dispatch.matchedPos();
			from = pos.pos + pos.len;
		}
		out.sort(Compare.compareInt);
		return out;
	}

	/** The `--macro` argument typing the copies of each composed module holding an embedded arm (`ids`) in the macro context. */
	public static function embeddedMacros(placements: String, ids: Array<Int>): Array<String> {
		final modules: Array<String> = [];
		for (p in parsePlacements(placements)) if (ids.contains(p.id)) {
			final root: Null<String> = CLASS_PATHS.find(r -> p.file.startsWith('$r/'));
			final relative: String = root == null ? p.file : p.file.substr(root.length + 1);
			final path: String = relative.endsWith('.hx') ? relative.substr(0, relative.length - '.hx'.length) : relative;
			final module: String = path.split('/').join('.');
			final typed: String = Path.withoutDirectory(path) == p.owner ? module : '$module.${p.owner}';
			modules.pushUnique(typed);
		}
		modules.sort(Compare.compareString);
		return [ for (m in modules) for (arg in ['--macro', '$m.__mutOn(0)']) arg ];
	}

	/**
	 * Compose the plan in `dir` into the worktree `tree` and compile it, leaving out the arms each failed round names: ready,
	 * with `<dir>/test.js` and `<dir>/map` written, or not. The tree is left composed. Each compile runs under `lease`, as it is
	 * when absent.
	 */
	public static function buildIn(dir: String, tree: String, ?lease: Command -> Command): ComposedBuild {
		final leased: Command -> Command = lease ?? (command -> command);
		final rounds: Int = Std.parseInt(Sys.getEnv('APQ_MUTATION_SCHEMA_ROUNDS') ?? '') ?? ROUNDS;
		final macroLog: String = Path.join([dir, 'macro-log']);
		final losses: Map<Int, CopyLoss> = [];
		final failed: ComposedBuild = { ready: false, losses: losses };
		var round: Int = 0;
		while (round < rounds) {
			round++;
			if (!compose(dir, tree)) return failed;
			if (round == 1 && dropOpen(dir, tree, losses) && !compose(dir, tree)) return failed;
			if (FileSystem.exists(macroLog)) FileSystem.deleteFile(macroLog);
			final build: Result = leased(
				cmd('haxe test-js-common.hxml ${Binaries.CODEGEN} -js ${Path.join([dir, 'test.js'])}')
					.at(tree)
					.env('APQ_MUTANT_MACRO_LOG', macroLog)
			).run();
			File.saveContent(Path.join([dir, 'build-$round.log']), build.out + build.err + build.failure);
			if (!build.ok) {
				final named: Array<Culprit> = culprits(read(dir, PLACEMENTS), build.out + build.err);
				if (named.length == 0) return failed;
				drop(dir, named, losses);
				continue;
			}
			final embeddedIds: Array<Int> = embedded(read(dir, PLAN), File.getContent(Path.join([dir, 'test.js'])));
			save(dir, 'embedded', embeddedIds);
			// a copy the build embeds as text is typed by no part of it, and one that does not compile there would break
			// every child compile of every arm: the build is redone once the embedded modules type
			if (embeddedIds.length > 0 && !checkEmbedded(dir, tree, round, embeddedIds, leased)) {
				clearEmbedded(dir, tree, round, embeddedIds, losses, leased);
				continue;
			}
			writeMap(dir, macroLog, losses);
			return { ready: true, losses: losses };
		}
		return failed;
	}

	/**
	 * The plan's rows (`<id>\t<file>\t<selector>\t<mutated-file>`, a path relative to `tree` or absolute) composed into
	 * `tree`, each composed file written over itself. Answers the placements, one row per plan row in plan order:
	 * `<id>\tok\t<file>\t<dispatch>\t<copyFrom>\t<copyTo>\t<owner>`, or `<id>\tskip\t<file>\t<reason>` for an arm left to a
	 * per-arm build. A file that does not parse leaves its arms out, never the run; a malformed row or an unreadable file throws.
	 */
	public static function composePlan(tree: String, plan: String): String {
		final rows: Array<{ id: Int, file: String, arm: SchemaArm }> = parsePlan(tree, plan);
		final files: Array<String> = [];
		for (row in rows) files.pushUnique(row.file);
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final placed: Map<Int, String> = [];
		for (file in files) composeFile(plugin, tree, file, [ for (row in rows) if (row.file == file) row.arm ], placed);
		return rows.map(row -> '${row.id}\t${placed[row.id] ?? 'skip\t${row.file}\tnot composed'}\n').join('');
	}

	/**
	 * The compiled JS of copy `id` of `method` in the composed build's `output`, from its name to its closing brace with the
	 * name put back to `method`, or null when the output holds no such function. JS has no grammar here: the function is cut
	 * by the layout Haxe's JS generator writes, a header line naming it and the first later line that closes a brace at the
	 * header's indentation.
	 */
	public static function copyOf(output: String, id: Int, method: String): Null<String> {
		final name: String = '__mut${id}_$method';
		final assigned: Int = output.indexOf('$name = function(');
		final at: Int = assigned >= 0 ? assigned : output.indexOf('$name: function(');
		if (at < 0) return null;
		final from: Int = output.lastIndexOf('\n', at) + 1;
		final header: String = output.substring(from, at);
		final pad: String = header.substr(0, header.length - header.ltrim().length);
		final close: Int = output.indexOf('\n$pad}', at);
		return close < 0 ? null : output.substring(at, close + pad.length + 2).replace(name, method);
	}

	/** The one reader of the `map` file `writeMap` writes: each arm's name to the id of its copy in the composed build. */
	public static function copiesOf(text: String): Map<String, Int> {
		final ids: Map<String, Int> = [];
		for (line in text.split('\n')) {
			final cells: Array<String> = line.split(' ');
			final id: Null<Int> = cells.length == 2 ? Std.parseInt(cells[1]) : null;
			if (id != null) ids[cells[0]] = id;
		}
		return ids;
	}

	/** Each placed id's state out of `MutationSchemaBuild.composePlan` rows: empty when composed, else the reason it was left out. */
	public static function placedOf(placements: String): Map<Int, String> {
		final placed: Map<Int, String> = [];
		for (line in placements.split('\n')) {
			final cells: Array<String> = line.split('\t');
			final id: Null<Int> = Std.parseInt(cells[0]);
			if (id != null && cells.length >= 2) placed[id] = cells[1] == 'ok' ? '' : cells[3] ?? 'not composed';
		}
		return placed;
	}

	/** Compose and build in a worktree of `base`, the answer left in `dir` as well: `state`, then `map` when it is ready. */
	public static function build(repo: String, dir: String, base: String, ?lease: Command -> Command): ComposedBuild {
		final tree: String = Path.join([dir, 'tree']);
		final built: ComposedBuild = composeAndBuild(repo, dir, tree, base, lease);
		// the answer first: every track waiting on it waits no longer than the build
		File.saveContent(Path.join([dir, 'state']), '${built.ready ? READY : FAILED}\n');
		cmd('git -C $repo worktree remove --force $tree').run();
		return built;
	}

	private static inline function inCopy(placed: Placement, line: Int): Bool {
		return placed.from <= line && line <= placed.to;
	}

	/** Compose and build until a build compiles or no culprit is left to drop. */
	private static function composeAndBuild(
		repo: String, dir: String, tree: String, base: String, lease: Null<Command -> Command>
	): ComposedBuild {
		final added: Result = cmd('git -C $repo worktree add --detach --quiet $tree $base').run();
		if (added.ok) return buildIn(dir, tree, lease);
		File.saveContent(Path.join([dir, 'why']), added.err + added.failure);
		return { ready: false, losses: [] };
	}

	/**
	 * Leave out every arm whose copy in the composed `tree` holds a statement nothing closes, and answer whether any was. The
	 * compiler stops at the first such error, so a round of the build would name one arm; the tokens name them all.
	 */
	private static function dropOpen(dir: String, tree: String, losses: Map<Int, CopyLoss>): Bool {
		final named: Array<Culprit> = openCopies(tree, read(dir, PLACEMENTS));
		if (named.length > 0) drop(dir, named, losses);
		return named.length > 0;
	}

	/** The tree reset and the plan composed into it (`composePlan`, its rows the placements); false on a failure. */
	private static function compose(dir: String, tree: String): Bool {
		final reset: Result = cmd('git -C $tree checkout -q -- .').run();
		if (!reset.ok) {
			append(dir, 'why', reset.err);
			return false;
		}
		try {
			File.saveContent(Path.join([dir, PLACEMENTS]), composePlan(tree, read(dir, PLAN)));
			return true;
		} catch (exception: Exception) {
			File.saveContent(Path.join([dir, PLACEMENTS]), '');
			append(dir, 'why', '${exception.message}\n');
			return false;
		}
	}

	/** Leave the arms `named` out of the next round's plan, each loss kept in `losses`. */
	private static function drop(dir: String, named: Array<Culprit>, losses: Map<Int, CopyLoss>): Void {
		for (culprit in named) losses[culprit.id] = culprit.loss;
		final kept: Array<String> = read(dir, PLAN).split('\n').filter(line -> !losses.exists(Std.parseInt(line.split('\t')[0]) ?? 0));
		File.saveContent(Path.join([dir, PLAN]), kept.join('\n'));
	}

	/** Type every module holding one of the embedded arms `ids` in the macro context over the composed tree. */
	private static function checkEmbedded(dir: String, tree: String, round: Int, ids: Array<Int>, lease: Command -> Command): Bool {
		final probe: String = Path.join([dir, 'probe']);
		if (!FileSystem.exists(probe)) FileSystem.createDirectory(probe);
		File.saveContent(Path.join([probe, 'AnyparseSchemaCheck.hx']), PROBE);
		final macros: Array<String> = embeddedMacros(read(dir, PLACEMENTS), ids);
		final checked: Result = lease(
			cmd('haxe -cp src -cp tools/src -cp $probe -main AnyparseSchemaCheck --interp --no-output $macros').at(tree)
		).run();
		File.saveContent(Path.join([dir, 'embedded-$round.log']), checked.out + checked.err + checked.failure);
		return checked.ok;
	}

	private static function parsePlacements(text: String): Array<Placement> {
		return [ for (line in text.split('\n')) {
			final cells: Array<String> = line.split('\t');
			if (cells.length >= 6 && cells[1] == 'ok') {
				id: Std.parseInt(cells[0]) ?? 0,
				file: cells[2],
				dispatch: Std.parseInt(cells[3]) ?? 0,
				from: Std.parseInt(cells[4]) ?? 0,
				to: Std.parseInt(cells[5]) ?? 0,
				owner: cells[6] ?? ''
			};
		} ];
	}

	private static function read(dir: String, name: String): String {
		final file: String = Path.join([dir, name]);
		return FileSystem.exists(file) ? File.getContent(file) : '';
	}

	private static function save(dir: String, name: String, ids: Array<Int>): Void {
		File.saveContent(Path.join([dir, name]), ids.map(id -> '$id\n').join(''));
	}

	private static function append(dir: String, name: String, text: String): Void {
		File.saveContent(Path.join([dir, name]), read(dir, name) + text);
	}

	/**
	 * Leave out the embedded arms `ids` whose copies the macro-context check names (all of them when it names none),
	 * recompose, and check again — the check takes seconds and the build minutes — until it passes or `CHECKS` ran out.
	 * The build itself compiled each of them, so no loss here is a cut's own error.
	 */
	private static function clearEmbedded(
		dir: String, tree: String, round: Int, ids: Array<Int>, losses: Map<Int, CopyLoss>, lease: Command -> Command
	): Void {
		var left: Array<Int> = ids;
		for (_ in 0...CHECKS) {
			final named: Array<Int> = culprits(read(dir, PLACEMENTS), read(dir, 'embedded-$round.log')).map(culprit -> culprit.id);
			final dropped: Array<Int> = named.length > 0 ? named : left;
			drop(
				dir, dropped.map(id -> { id: id, loss: NoForm('its module, which the build embeds as text, does not type as a macro') }),
				losses
			);
			left = left.filter(id -> !dropped.contains(id));
			save(dir, 'embedded', left);
			if (!compose(dir, tree) || left.length == 0 || checkEmbedded(dir, tree, round, left, lease)) return;
		}
	}

	/**
	 * The answer of a build that compiled: `<arm> <id>` for every composed arm whose switch no compile-time code reached; why
	 * each other arm of the plan is left out goes into `losses`.
	 */
	private static function writeMap(dir: String, macroLog: String, losses: Map<Int, CopyLoss>): Void {
		final reached: Array<String> = FileSystem.exists(macroLog) ? File.getContent(macroLog).split('\n').map(l -> l.split('\t')[0]) : [];
		final names: Map<String, String> = [];
		for (line in read(dir, 'names').split('\n')) {
			final space: Int = line.indexOf(' ');
			if (space > 0) names[line.substr(0, space)] = line.substr(space + 1);
		}
		final map: StringBuf = new StringBuf();
		for (id => reason in placedOf(read(dir, PLACEMENTS))) {
			if (reason != '')
				losses[id] = NoForm(reason)
			else if (reached.contains('$id'))
				losses[id] = NoForm(COMPILE_TIME)
			else
				map.add('${names['$id'] ?? ''} $id\n');
		}
		File.saveContent(Path.join([dir, 'map']), map.toString());
	}

	/** The plan's rows, each arm's mutated file read; throws on a malformed row or an unreadable file. */
	private static function parsePlan(tree: String, plan: String): Array<{ id: Int, file: String, arm: SchemaArm }> {
		return [ for (line in plan.split('\n')) if (line.trim() != '') {
			final cells: Array<String> = line.split('\t');
			final id: Int = SourceText.parseStrictSignedInt(cells[0]) ?? 0;
			if (cells.length != 4 || id <= 0) throw new Exception('a plan row is <id>\\t<file>\\t<selector>\\t<mutated-file>, got "$line"');
			{ id: id, file: cells[1], arm: { id: id, select: cells[2], mutated: File.getContent(inTree(tree, cells[3])) } };
		} ];
	}

	/** `file`'s arms composed into it under `tree` (written over it when anything changed), each arm's placement row into `placed`. */
	private static function composeFile(
		plugin: GrammarPlugin, tree: String, file: String, arms: Array<SchemaArm>, placed: Map<Int, String>
	): Void {
		final path: String = inTree(tree, file);
		final source: String = File.getContent(path);
		final parsed: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
		if (parsed == null) {
			for (arm in arms) placed[arm.id] = 'skip\t$file\tthe file does not parse';
			return;
		}
		final composed: SchemaFile = MutationSchema.compose(source, parsed, plugin, arms);
		for (at in composed.placements)
			placed[at.id] = at.skip != null
				? 'skip\t$file\t${at.skip}' : 'ok\t$file\t${at.dispatch}\t${at.copyFrom}\t${at.copyTo}\t${at.owner}';
		if (composed.text != source) File.saveContent(path, composed.text);
	}

	/** A plan path as the composition reads it: relative to the composed `tree` unless absolute. */
	private static function inTree(tree: String, path: String): String {
		return Path.isAbsolute(path) ? path : Path.join([tree, path]);
	}

}
