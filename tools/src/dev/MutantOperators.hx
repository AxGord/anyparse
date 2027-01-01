package dev;

import anyparse.check.LintConfig;
import anyparse.check.scan.CheckScan;
import anyparse.check.scan.OperandBinder;
import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.ArmTypePath;
import anyparse.query.Engine;
import anyparse.query.FileIdentity;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.IndexScope;
import anyparse.query.Meta;
import anyparse.query.NominalTypes;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import anyparse.query.Selector;
import anyparse.query.ShapeVocab;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeSyntax.TypeSyntaxReader;
import anyparse.query.cli.command.LintCommand.LintRange;
import anyparse.runtime.LineIndex;
import anyparse.runtime.Span;
import dev.ArmRegistry.ArmRegistryError;
import dev.MutantSite.MutantAddress;
import dev.MutationArm.ArmCut;
import dev.MutationReach.ReachPlan;
import devkit.AutoKiller;
import devkit.Command;
import devkit.Result;
import haxe.ds.Either;
import haxe.io.Path;

using Lambda;
using StringTools;

/** The code one mutant changes, free of its position: what stays the same where the rest of the member is laid out anew. */
typedef MutantCode = {

	/** The expression or statement the operator changes: a condition, a returned value, a junction, a deleted statement. */
	final part: QueryNode;

	/** What tells two mutants of one `part` apart: the value put in its place, the argument it is given to. */
	final detail: String;

	/** The nodes of the member around `part`, the nearest first. */
	final around: Array<QueryNode>;

}

/** One generated mutant of a method: the node it changes, the operator that made it, and its `hxq patch` pair inside the method. */
typedef Mutant = {

	/** The node the mutant changes: the address a `MutantLedger` acceptance is keyed by. */
	final address: MutantAddress;

	/** The operator that made it, the ledger's `--operator`. */
	final mutator: String;

	/** The 1-based line of the code it replaces. */
	final line: Int;

	/** A fragment of the method that occurs in it once. */
	final find: String;

	/** The fragment as the mutant has it. */
	final replace: String;

	/** The code the mutant changes, by which the same mutation is found in the member at another commit. */
	final code: MutantCode;

};

/** The mutants of a commit range, and each changed member that gets none. */
typedef MutantPlan = {

	final mutants: Array<Mutant>;

	/** Additional whole-member mutants that can satisfy pins. */
	final controlMutants: Array<Mutant>;

	/** `<member>\t<reason>` per member left out. */
	final unmapped: Array<String>;

};

/** A changed file as the run's index holds it: the key it is indexed under, so its operands are typed across files. */
typedef TypedSource = {

	/** The path `index` keys the file by. */
	final file: String;

	final index: SymbolIndex;

}

/** What the operators read the types of a method's operands with, in one file. */
private typedef OperandTyping = {

	/** The type each operand is expected to have where it is written: a callee's parameter, a local's annotation. */
	final binder: OperandBinder;

	/** The written type of an expression's own value. */
	final typeOf: QueryNode -> Null<String>;

	final syntax: TypeSyntaxReader;

}

/**
 * A literal a return may hand back instead of its value, the operator
 * that does it, and the literal used when the value already is that one.
 */
private typedef ReturnDefault = { final mutator: String; final text: String; final otherwise: Null<String>; };

/** The node kinds the operators read, out of the grammar's shape. */
private typedef OperatorKinds = {

	/** The constructs whose condition is their first child: `if`, `while`, the ternary. */
	final conditionFirst: Array<String>;

	/** The constructs whose condition is their last child: `do … while`. */
	final conditionLast: Array<String>;

	final loops: Array<String>;
	final and: Null<String>;
	final or: Null<String>;
	final returns: Array<String>;

	/** The function values nested in a method: a return inside one returns from it, not from the method. */
	final nested: Array<String>;

	/** The statement lists every child of which is a statement. */
	final lists: Array<String>;

	/** The switch arms, whose children are patterns and a guard before their statements. */
	final arms: Array<String>;

	/** The kinds a child is a statement by where its parent holds more than statements: a switch arm, a lambda's body, an if's branch. */
	final armStatements: Array<String>;

	/** The arrow lambdas, whose block body is a statement list too. */
	final arrows: Array<String>;

	/** The `if` statements, each of whose children after the condition is a branch. */
	final ifStatements: Array<String>;

	/** The local declarations: deleting one leaves its readers unbound, a compile error and no mutant. */
	final declarations: Array<String>;

	/**
	 * The value returns and throws: the last statement of a method's own body
	 * ends it, and deleting it is a "Missing return" compile error, no mutant.
	 */
	final tails: Array<String>;

	final opaque: Array<String>;
	final params: Array<String>;
	final boolLit: Null<String>;
	final paren: Null<String>;
	final block: Null<String>;
	final call: Null<String>;

	/** The local declarations whose only child is the value they are initialised with. */
	final locals: Array<String>;

	/** The type names that admit the absent value, `Null<T>`. */
	final nullables: Array<String>;

};

/** Resolves pin targets at the tip and plans the additional cuts enabled by each whole member. */
@:nullSafety(Strict) private class AutoControlPlan {

	public static function filesOf(
		controls: Array<AutoKiller>, after: Map<String, Null<String>>, read: String -> Null<String>
	): Map<String, Null<String>> {
		return [
			for (control in controls)
				(control.type: String) => MutationArm.fileWith(control.type, candidate -> {
					final text: Null<String> = after[candidate] ?? read(candidate);
					after[candidate] = text;
					return text != null;
				})
		];
	}

	public static function add(
		plan: MutantPlan, controls: Array<AutoKiller>, files: Map<String, Null<String>>, after: Map<String, Null<String>>,
		trees: Map<String, Null<QueryNode>>, built: Array<String>, typing: () -> Map<String, TypedSource>
	): Void {
		var typed: Null<Map<String, TypedSource>> = null;
		final regular: Map<String, Bool> = [
			for (mutant in plan.mutants) '${MutantSite.spell(mutant.address)}\t${mutant.mutator}' => true
		];
		for (control in controls) {
			final type: String = control.type;
			final member: String = control.member;
			final file: String = files[type] ?? '';
			final source: Null<String> = after[file];
			final tree: Null<QueryNode> = trees[file];
			if (source == null || tree == null || !MutationArm.composable(file, built)) {
				plan.unmapped.push('$type.$member\tno composable source at the commit');
				continue;
			}
			final whole: LintRange = [{ from: 1, to: new LineIndex(source).lineColAt(source.length).line }];
			final selector: String = AutoKillerReader.selectorOf(type, member);
			typed ??= typing();
			switch MutantOperators.ofMethod(type, member, source, tree, whole, typed[file], selector) {
				case Left(why):
					plan.unmapped.push('$type.$member\t$why');
				case Right(made):
					for (mutant in made) if (!regular.exists('${MutantSite.spell(mutant.address)}\t${mutant.mutator}'))
						plan.controlMutants.push(mutant);
			}
		}
	}

}

/**
 * The generated mutants of a slice: the one answer to "which mutants do the typed operators make on the changed lines of a
 * range's changed methods". A mutant is an ephemeral arm — the `hxq patch` find/replace pair a hand arm carries (`cutOf`), its
 * find widened over the enclosing nodes until it occurs once in the method, never written to the registry — addressed by its
 * `MutantSite`, so a `MutantLedger` acceptance applies to it. The operators read the grammar's shape and the method's written
 * return type: a condition made false or true (a loop's only false: a loop made endless hangs rather than fails), one operand of
 * `&&` / `||` dropped, a returned value replaced by the default of the declared return type, an ordering comparison flipped at
 * its boundary, and a statement deleted — of a block, a switch arm or a lambda's block body, an unbraced `if` branch emptied
 * instead — a local declaration aside — and, typed through the run's index, the absent value handed to an argument whose
 * parameter, or to a local whose annotation and value, the code writes
 * nullable. A changed member `MutationReach.plan` cannot switch gets no
 * mutant and is listed with its reason; whether a method also runs at compile time only a recording run (`--reach`) can tell.
 */
@:nullSafety(Strict) final class MutantOperators {

	public static final CONDITION_FALSE: String = 'condition-false';
	public static final CONDITION_TRUE: String = 'condition-true';
	public static final DROP_LEFT: String = 'drop-left-operand';
	public static final DROP_RIGHT: String = 'drop-right-operand';
	public static final RETURN_DEFAULT: String = 'return-default';
	public static final RETURN_FALSE: String = 'return-false';
	public static final RETURN_TRUE: String = 'return-true';
	public static final BOUNDARY_FLIP: String = 'boundary-flip';
	public static final DELETE_STATEMENT: String = 'delete-statement';
	public static final ARGUMENT_NULL: String = 'argument-null';
	public static final INITIALIZER_NULL: String = 'initializer-null';

	/** The member kind a mutant cuts: the operators rewrite method bodies only. */
	private static final METHOD_KIND: String = 'FnMember';

	/** The kind of a written type reference by name, whose name is the type's and whose children are its arguments. */
	private static final NAMED_TYPE_KIND: String = 'Named';

	/**
	 * The Haxe literals the operators write, also the name a boolean literal
	 * node carries; the grammar's construct builder is no part of the dev build.
	 */
	private static final TRUE_TEXT: String = 'true';

	/** The annotation of a type a macro builds: its file is compiled per arm, never composed. */
	private static final BUILD_META: String = '@:build';

	/** The ordering comparisons, each with the operator it flips to at its boundary; the grammar's shape names no ordering set. */
	private static final BOUNDARY: Map<String, String> = ['Lt' => '<=', 'LtEq' => '<', 'Gt' => '>=', 'GtEq' => '>'];

	private static final FALSE_TEXT: String = 'false';
	private static final ZERO_TEXT: String = '0';
	private static final MINUS_ONE_TEXT: String = '-1';
	private static final ABSENT_TEXT: String = 'null';
	private static final EMPTY_ARRAY_TEXT: String = '[]';
	private static final EMPTY_BLOCK_TEXT: String = '{}';

	private final _sites: Map<String, Array<QueryNode>> = [];
	private final _path: Array<QueryNode> = [];
	private final _out: Array<Mutant> = [];
	private final _plugin: HaxeQueryPlugin;
	private final _kinds: OperatorKinds;
	private final _source: String;
	private final _root: QueryNode;
	private final _type: String;
	private final _method: String;
	private final _span: Span;
	private final _index: LineIndex;
	private final _lines: LintRange;
	private final _defaults: Array<ReturnDefault>;
	private final _typing: Null<OperandTyping>;
	private final _closer: CutCloser;

	private function new(
		plugin: HaxeQueryPlugin, source: String, root: QueryNode, type: String, method: String, member: QueryNode, span: Span,
		windows: LintRange, typing: Null<OperandTyping>
	) {
		_typing = typing;
		_plugin = plugin;
		_source = source;
		_root = root;
		_type = type;
		_method = method;
		_span = span;
		_kinds = kindsOf(plugin.refShape());

		_index = new LineIndex(source);
		_lines = ChangedMembers.linesWithin(windows, _index.lineColAt(span.from).line, _index.lineColAt(span.to - 1).line);
		_defaults = defaultsOf(member, _kinds);
		_closer = new CutCloser(source, plugin, member);
	}

	/**
	 * Every mutant of the nodes under `node`, `nested` when it is inside a function value; macro reification is not walked.
	 */
	private function visit(node: QueryNode, nested: Bool): Void {
		_path.push(node);
		for (child in node.children) if (!_kinds.opaque.contains(child.kind)) {
			mutate(child, node, nested);
			visit(child, nested || _kinds.nested.contains(child.kind));
		}
		_path.pop();
	}

	/** Every mutant the operators make of `node`, a child of `parent`; `nested` when it is inside a function value. */
	private function mutate(node: QueryNode, parent: QueryNode, nested: Bool): Void {
		final kids: Array<QueryNode> = node.children;
		final condition: Null<QueryNode> = conditionOf(node, _kinds);
		if (condition != null) {
			literal(node, CONDITION_FALSE, condition, FALSE_TEXT);
			if (!_kinds.loops.contains(node.kind)) literal(node, CONDITION_TRUE, condition, TRUE_TEXT);
		}
		if (kids.length == 2) binary(node, kids[0], kids[1]);
		absent(node, parent);
		if (!nested && kids.length == 1 && _kinds.returns.contains(node.kind)) for (d in _defaults)
			literal(node, d.mutator, kids[0], textOf(kids[0]) == d.text ? d.otherwise : d.text);
		if (statement(node, parent))
			cut(node, DELETE_STATEMENT, node.span, '', node.span)
		else if (branch(node, parent))
			cut(node, DELETE_STATEMENT, node.span, EMPTY_BLOCK_TEXT, node.span);
	}

	/**
	 * The mutant of `site` that replaces `part` by `text`, when `part` is not already that. `owner` is the node that says what `part` is
	 * where its own text does not: the call an argument is handed to, the local an initializer belongs to.
	 */
	private function literal(site: QueryNode, mutator: String, part: QueryNode, text: Null<String>, ?owner: QueryNode): Void {
		if (text == null || textOf(part) == text) return;
		final detail: String = owner == null ? text : '${owner.children.indexOf(part)} $text';
		cut(site, mutator, part.span, text + _closer.after(site, _path, part.span), part.span, owner ?? part, detail);
	}

	/**
	 * The mutant of `site` that replaces the code `replaced` by `by`, made when the line `at` starts on is a changed one: its find is
	 * the narrowest of `replaced`, `site` and the nodes around it that occurs in the method once.
	 */
	private function cut(
		site: QueryNode, mutator: String, replaced: Null<Span>, by: String, at: Null<Span>, ?part: QueryNode, detail: String = ''
	): Void {
		if (replaced == null || at == null) return;
		final line: Int = _index.lineColAt(at.from).line;
		if (!_lines.exists(w -> w.from <= line && line <= w.to)) return;
		final number: Int = sitesOf(site.kind).indexOf(site);
		if (number < 0) return;
		final whole: String = _source.substring(_span.from, _span.to);
		final outers: Array<Null<Span>> = [replaced, site.span].concat([ for (i in 0..._path.length) _path[_path.length - 1 - i].span ]);
		for (outer in outers) if (outer != null && outer.from <= replaced.from && replaced.to <= outer.to) {
			final find: String = _source.substring(outer.from, outer.to);
			if (once(whole, find)) {
				final chain: Array<QueryNode> = _path.concat([site]);
				chain.reverse();
				final changed: QueryNode = part ?? site;
				final made: Mutant = {
					address: { type: _type, member: _method, site: '${site.kind}:$number' },
					mutator: mutator,
					line: line,
					find: find,
					replace: _source.substring(outer.from, replaced.from) + by + _source.substring(replaced.to, outer.to),
					code: { part: changed, detail: detail, around: chain.slice(chain.indexOf(changed) + 1) }
				};
				_out.push(made);
				return;
			}
		}
	}

	/** Whether `node`, a child of `parent`, is a statement a mutant may delete. */
	private function statement(node: QueryNode, parent: QueryNode): Bool {
		return _kinds.lists.contains(parent.kind)
			? !_kinds.declarations.contains(node.kind) && !endsBody(node, parent)
			: (_kinds.arms.contains(parent.kind) || lambdaBody(parent)) && _kinds.armStatements.contains(node.kind);
	}

	/** The nodes of `kind` in the method, in document order: the index a `MutantSite` address counts. */
	private function sitesOf(kind: String): Array<QueryNode> {
		final known: Null<Array<QueryNode>> = _sites[kind];
		if (known != null) return known;
		final member: String = ArmTypePath.select(_type, '$METHOD_KIND:$_method');
		final found: Array<QueryNode> = Engine.select(_root, Selector.parse('$member >> $kind'), _plugin.selectKindEquivalence());
		_sites[kind] = found;
		return found;
	}

	private function textOf(node: QueryNode): String {
		final at: Null<Span> = node.span;
		return at == null ? '' : _source.substring(at.from, at.to);
	}

	/** The mutants of a binary `node`: either operand of a junction dropped, an ordering comparison flipped at its boundary. */
	private function binary(node: QueryNode, left: QueryNode, right: QueryNode): Void {
		if (node.kind == _kinds.and || node.kind == _kinds.or) {
			cut(node, DROP_LEFT, node.span, textOf(right), left.span);
			cut(node, DROP_RIGHT, node.span, textOf(left) + _closer.after(node, _path, node.span), right.span);
		}
		final flipped: Null<String> = BOUNDARY[node.kind];
		final from: Null<Span> = left.span;
		final to: Null<Span> = right.span;
		if (flipped == null || from == null || to == null) return;
		final gap: Span = new Span(from.to, to.from);
		cut(node, BOUNDARY_FLIP, gap, ' $flipped ', gap);
	}

	/** Whether `parent`, the node the walk stands on, is the body of an arrow lambda. */
	private function lambdaBody(parent: QueryNode): Bool {
		final owner: Null<QueryNode> = _path.length > 1 ? _path[_path.length - 2] : null;
		return owner != null && _kinds.arrows.contains(owner.kind) && owner.children[owner.children.length - 1] == parent;
	}

	/** Whether `node` is an unbraced branch of the `if` statement `parent`: deleting it leaves an empty block in its place. */
	private function branch(node: QueryNode, parent: QueryNode): Bool {
		return _kinds.ifStatements.contains(parent.kind)
			&& parent.children.indexOf(node) > 0
			&& node.kind != _kinds.block
			&& _kinds.armStatements.contains(node.kind);
	}

	/** Whether `node` is a value return or a throw that ends the method's own body, the list `parent` the walk entered from the member. */
	private function endsBody(node: QueryNode, parent: QueryNode): Bool {
		return _kinds.tails.contains(node.kind) && _path.length == 2 && parent.children[parent.children.length - 1] == node;
	}

	/**
	 * The mutant that hands `node` the absent value where its type admits one: an argument whose parameter is written nullable
	 * where the callee is declared, or the initializer of a local written nullable whose own value is nullable as well — the
	 * type checker holds a local initialised with a value it knows is not null as not null, and `null` there would not compile.
	 */
	private function absent(node: QueryNode, parent: QueryNode): Void {
		final typing: Null<OperandTyping> = _typing;
		if (typing == null) return;
		final syntax: TypeSyntaxReader = typing.syntax;
		// a written type admits the absent value when its outer name is a nullable wrapper
		final nullable: Null<String> -> Bool = text -> {
			final outer: Null<String> = text == null ? null : NominalTypes.outerNominalOf(text, syntax);
			outer != null && _kinds.nullables.contains(outer);
		};
		final argument: Bool = parent.kind == _kinds.call && parent.children.indexOf(node) > 0;
		final initializer: Bool = _kinds.locals.contains(parent.kind) && parent.children.length == 1;
		if (!(argument || initializer) || !nullable(typing.binder.expectedTypeOf(node)?.text)) return;
		if (argument || nullable(typing.typeOf(node)))
			literal(node, argument ? ARGUMENT_NULL : INITIALIZER_NULL, node, ABSENT_TEXT, parent);
	}

	/**
	 * The mutants of the method `method` of `type` (a type path as an arm spells it) in `source`, parsed as `root`, on the lines
	 * of `windows` (`ChangedMembers.changedLines`), its operands typed through `typed` when given. Left when the method is not
	 * declared exactly once: a site needs one.
	 */
	public static function ofMethod(
		type: String, method: String, source: String, root: QueryNode, windows: LintRange, ?typed: TypedSource, ?selector: String
	): Either<String, Array<Mutant>> {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final found: Array<QueryNode> = Engine.select(
			root, Selector.parse(selector ?? ArmTypePath.select(type, '$METHOD_KIND:$method')), plugin.selectKindEquivalence()
		);
		if (found.length != 1) return Left('declared ${found.length} times: a mutant site needs the method declared once');
		final member: QueryNode = found[0];
		final span: Null<Span> = member.span;
		if (span == null) return Left('no source span');
		final walk: MutantOperators = new MutantOperators(
			plugin, source, root, type, method, member, span, windows, typed == null ? null : typingOf(plugin, typed, source, root)
		);
		walk.visit(member, false);
		return Right(walk._out);
	}

	/** `mutant` as the cut of an arm record: the find/replace payload `MutationArm.cuts` makes of a hand arm. */
	public static function cutOf(mutant: Mutant): ArmCut {
		return Find(
			mutant.address.type, mutant.address.member, METHOD_KIND, '${mutant.find + MutationArm.SECTION_BREAK + mutant.replace}\n'
		);
	}

	/**
	 * The shape of the method `method` of `type` in `source` once each find of `sections` (find, replace, find, replace, …) is
	 * replaced in it, in order, each occurring in the method once as `hxq patch` takes it — with every constant condition folded,
	 * so a mutant that makes a condition true and a hand arm that keeps its branch make one shape. Null when a find does not occur
	 * once, the method is not declared once, or the result does not parse.
	 */
	public static function shapeAfter(source: String, type: String, method: String, sections: Array<String>): Null<String> {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final kinds: OperatorKinds = kindsOf(plugin.refShape());
		final selector: Selector = Selector.parse(ArmTypePath.select(type, '$METHOD_KIND:$method'));
		var text: String = source;
		var at: Int = 0;
		while (true) {
			final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, text);
			final found: Array<QueryNode> = tree == null ? [] : Engine.select(tree, selector, plugin.selectKindEquivalence());
			final member: Null<QueryNode> = found.length == 1 ? found[0] : null;
			final span: Null<Span> = member?.span;
			if (member == null || span == null) return null;
			if (at + 1 >= sections.length) {
				final folded: Array<QueryNode> = fold(member, kinds);
				return folded.length == 1 ? MutantSite.hash(folded[0]) : null;
			}
			final body: String = text.substring(span.from, span.to);
			final find: String = sections[at];
			if (!once(body, find)) return null;
			final from: Int = span.from + body.indexOf(find);
			text = text.substring(0, from) + sections[at + 1] + text.substring(from + find.length);
			at += 2;
		}
	}

	/**
	 * The mutants of the range `base`..`tip` of `repo` and its unmapped members, the changed members read off the report of
	 * `apq changed` run through the launcher of `launcherTree` (`ChangedMembers.of`) and planned as `MutationReach.plan` plans a
	 * recording; Left names a report that failed.
	 */
	public static function planOf(
		repo: String, launcherTree: String, base: String, tip: String, ?controls: Array<AutoKiller>
	): Either<String, MutantPlan> {
		final files: Array<String> = changedFiles(repo, base, tip).filter(f -> f.endsWith('.hx'));
		final shown: Array<String> = [ for (file in files) for (arg in ['--diff', file]) arg ];
		final report: Result = Command.of(LauncherEnv.haxeCall(launcherTree, ['changed', '$base..$tip'].concat(shown))).at(repo).run();
		if (!report.ok) return Left('apq changed $base..$tip failed: ${MutationSlot.oneLine(report.err + report.failure)}');
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final after: Map<String, Null<String>> = [ for (file in files) file => blob(repo, tip, file) ];
		final pinned: Array<AutoKiller> = controls ?? [];
		final controlFiles: Map<String, Null<String>> = AutoControlPlan.filesOf(pinned, after, file -> blob(repo, tip, file));
		final trees: Map<String, Null<QueryNode>> = [];
		for (file => text in after) trees[file] = text == null ? null : ParseGate.parseOrNull(plugin, text);
		final built: Array<String> = [ for (file => tree in trees) {
			final text: Null<String> = after[file];
			if (tree != null && text != null && Meta.find(tree, plugin.metaShape(), text).exists(h -> h.annotation == BUILD_META)) file;
		} ];
		final reach: ReachPlan = MutationReach.plan(ChangedMembers.of(report.out), file -> after[file], built);
		final plan: MutantPlan = { mutants: [], controlMutants: [], unmapped: reach.unmapped.copy() };
		final windows: Map<String, LintRange> = [];
		var typed: Null<Map<String, TypedSource>> = null;
		for (target in reach.targets) {
			final text: Null<String> = after[target.file];
			final tree: Null<QueryNode> = trees[target.file];
			if (text == null || tree == null) continue;
			final lines: LintRange = windows[target.file] ?? ChangedMembers.changedLines(blob(repo, base, target.file), text);
			windows[target.file] = lines;
			final cut: Int = target.member.lastIndexOf('.');
			if (typed == null) typed = typedAt(repo, after);
			final at: Null<TypedSource> = typed[target.file];
			switch ofMethod(target.member.substring(0, cut), target.member.substr(cut + 1), text, tree, lines, at) {
				case Left(why):
					plan.unmapped.push('${target.member}\t$why');
				case Right(made):
					for (mutant in made) plan.mutants.push(mutant);
			}
		}
		AutoControlPlan.add(plan, pinned, controlFiles, after, trees, built, () -> typed ?? typedAt(repo, after));
		return Right(plan);
	}

	/**
	 * One row per arm the range `base`..`tip` of `repo` added to the registry: the generated mutant of `mutants` that makes the
	 * method the arm makes (`shapeAfter`), or that none does, or why the arm cannot be compared.
	 */
	public static function reproductions(repo: String, base: String, tip: String, mutants: Array<Mutant>): Array<String> {
		final rows: Array<String> = [];
		final shapes: Map<Int, Null<String>> = [];
		final documents: Array<String> = changedFiles(repo, base, tip)
			.filter(f -> f.startsWith('${ArmRegistry.DIRECTORY}/') && f.endsWith('.json'));
		for (document in documents) {
			final now: Null<String> = blob(repo, tip, document);
			if (now == null) continue;
			final was: Null<String> = blob(repo, base, document);
			final added: Array<String> = try {
				final before: Array<String> = was == null ? [] : ArmRegistry.parse(was).map(r -> r.key);
				[ for (record in ArmRegistry.parse(now)) if (!before.contains(record.key)) record.key ];
			} catch (exception: ArmRegistryError) {
				rows.push('arm  $document  not compared  ${exception.message}');
				[];
			}
			final cuts: Map<String, ArmCut> = MutationArm.cuts(now, added, document);
			for (name in added) rows.push('arm  $name  ' + switch cuts[name] {
				case Find(armType, armMethod, kind, payload) if (kind == METHOD_KIND):
					reproduction(repo, tip, armType, armMethod, payload, mutants, shapes);
				case Find(_, _, kind, _): 'not compared  a $kind arm: the operators cut methods only';
				case Force(_, _, _, _): 'not reproduced  a force arm: no operator returns first thing';
				case Unrenderable(why): 'not compared  $why';
				case null: 'not compared  no cut';
			});
		}
		return rows;
	}

	/** `dev mutation-arm --auto-list <base>..<tip>`: print the range's mutants, its unmapped members and its arms' reproduction. */
	public static function list(repo: String, range: String): Int {
		final ends: Array<String> = range.split('..');
		final base: Null<String> = ends.length == 2 ? revision(repo, ends[0]) : null;
		final tip: Null<String> = ends.length == 2 ? revision(repo, ends[1]) : null;
		if (base == null || tip == null) return refuse('"$range" is no <base>..<tip> of two commits');
		final plan: MutantPlan = switch planOf(repo, repo, base, tip) {
			case Left(why): return refuse(why);
			case Right(made): made;
		}
		final arms: Array<String> = reproductions(repo, base, tip, plan.mutants);
		Sys.println(
			'auto-mutants of $range: ${plan.mutants.length} mutant(s), ${plan.unmapped.length} member(s) unmapped, '
			+ '${arms.filter(row -> row.contains('  reproduced  ')).length} of ${arms.length} added arm(s) reproduced'
		);
		for (mutant in plan.mutants) Sys.println('mutant  ${MutantSite.spell(mutant.address)}  ${mutant.mutator}  line ${mutant.line}');
		for (row in plan.unmapped) Sys.println('unmapped  ${row.replace('\t', '  ')}');
		for (row in arms) Sys.println(row);
		return 0;
	}

	/**
	 * The commit id `rev` names in `repo`, or null when it names none.
	 */
	public static function revision(repo: String, rev: String): Null<String> {
		final resolved: Result = Command.of(['git', '-C', repo, 'rev-parse', '--verify', '$rev^{commit}']).run();
		return resolved.ok ? resolved.out.trim() : null;
	}

	/** The row of one hand arm: the mutant of `mutants` whose method has the arm's shape, or why none has. */
	private static function reproduction(
		repo: String, tip: String, type: String, method: String, payload: String, mutants: Array<Mutant>, shapes: Map<Int, Null<String>>
	): String {
		final file: Null<String> = changedSource(repo, tip, type);
		if (file == null) return 'not compared  $type is in no source root at the tip';
		final source: Null<String> = blob(repo, tip, file);
		final sections: Array<String> = payload.substr(0, payload.length - 1).split(MutationArm.SECTION_BREAK);
		final shape: Null<String> = source == null ? null : shapeAfter(source, type, method, sections);
		if (source == null || shape == null) return 'not compared  a find does not occur once in $type.$method, byte for byte';
		for (i => mutant in mutants) if (mutant.address.type == type && mutant.address.member == method) {
			if (!shapes.exists(i)) shapes[i] = shapeAfter(source, type, method, [mutant.find, mutant.replace]);
			if (shapes[i] == shape) return 'reproduced  ${MutantSite.spell(mutant.address)}  ${mutant.mutator}';
		}
		return 'not reproduced';
	}

	/** The file of `type` at `tip`, under the roots an arm's type may live in. */
	private static function changedSource(repo: String, tip: String, type: String): Null<String> {
		return MutationArm.fileWith(type, file -> blob(repo, tip, file) != null);
	}

	/** The kinds the operators read, out of `shape`. */
	private static function kindsOf(shape: RefShape): OperatorKinds {
		final one: Null<String> -> Array<String> = kind -> kind == null ? [] : [kind];
		return {
			conditionFirst: (shape.conditionFirstChildKinds ?? []).concat(one(shape.ternaryKind)),
			conditionLast: shape.conditionLastChildKinds ?? [],
			loops: ShapeVocab.loopKinds(shape),
			and: shape.logicalAndKind,
			or: shape.logicalOrKind,
			returns: ShapeVocab.returnKinds(shape),
			nested: ShapeVocab.nestedFunctionKinds(shape),
			lists: ShapeVocab.statementBlockKinds(shape),
			arms: ShapeVocab.switchArmKinds(shape),
			armStatements: ShapeVocab.returnStatementKinds(shape)
				.concat(ShapeVocab.ifKinds(shape))
				.concat(ShapeVocab.statementLoopKinds(shape))
				.concat(ShapeVocab.tryKinds(shape))
				.concat(shape.switchStatementKinds ?? [])
				.concat(shape.throwKinds ?? [])
				.concat(one(shape.exprStatementKind))
				.concat(one(shape.breakStatementKind))
				.concat(one(shape.continueStatementKind))
				.concat(one(shape.blockStmtKind)),
			declarations: (shape.localDeclKinds ?? []).concat(shape.staticLocalDeclKinds ?? [])
				.concat(ShapeVocab.localFunctionScopeKinds(shape)),
			tails: one(shape.returnStatementKind).concat(shape.throwKinds ?? []),
			arrows: ShapeVocab.arrowLambdaKinds(shape),
			ifStatements: shape.ifStatementKinds ?? [],
			opaque: shape.opaqueKinds ?? [],
			params: shape.paramKinds ?? [],
			boolLit: shape.boolLitKind,
			paren: shape.parenKind,
			block: shape.blockStmtKind,
			call: shape.callKind,
			locals: shape.localDeclKinds ?? [],
			nullables: shape.nullableWrapperTypeNames ?? []
		};
	}

	/**
	 * The literals a return of `member` may hand back instead of its value, by the return type it writes: both booleans, a
	 * number's zero, the absent value of a nullable type, an empty array. None for any other type, or none written: a literal the
	 * type does not hold is a compile error, not a mutant.
	 */
	private static function defaultsOf(member: QueryNode, kinds: OperatorKinds): Array<ReturnDefault> {
		final heads: Array<QueryNode> = member.children.filter(c -> !kinds.params.contains(c.kind));
		final written: Null<QueryNode> = heads.length == 2 ? heads[0] : null;
		if (written == null || written.kind != NAMED_TYPE_KIND) return [];
		return switch written.name {
			case 'Bool': [
				{ mutator: RETURN_FALSE, text: FALSE_TEXT, otherwise: null },
				{ mutator: RETURN_TRUE, text: TRUE_TEXT, otherwise: null }
			];
			case 'Int', 'UInt', 'Float': [{ mutator: RETURN_DEFAULT, text: ZERO_TEXT, otherwise: MINUS_ONE_TEXT }];
			case 'Null': [{ mutator: RETURN_DEFAULT, text: ABSENT_TEXT, otherwise: null }];
			case 'Array': [{ mutator: RETURN_DEFAULT, text: EMPTY_ARRAY_TEXT, otherwise: null }];
			case _: [];
		}
	}

	/**
	 * `node` with its constant conditions folded — a conditional or a junction whose condition or operand is a boolean literal
	 * becomes what it evaluates to — and a block in a statement list (`body`: the block body of an arrow lambda) spliced into it;
	 * none, or several nodes, where it folds away.
	 */
	private static function fold(node: QueryNode, kinds: OperatorKinds, body: Bool = false): Array<QueryNode> {
		final kids: Array<QueryNode> = node.children;
		if (node.kind == kinds.paren && kids.length == 1) return fold(kids[0], kinds);
		final folded: Null<Array<QueryNode>> = foldConstant(node, kinds);
		if (folded != null) return folded;
		final list: Bool = body || kinds.lists.contains(node.kind) || kinds.arms.contains(node.kind);
		final parts: Array<QueryNode> = [];
		for (i => kid in kids) for (part in fold(kid, kinds, kinds.arrows.contains(node.kind) && i == kids.length - 1))
			if (list && part.kind == kinds.block)
				for (inner in part.children) parts.push(inner)
			else
				parts.push(part);
		return [new QueryNode(node.kind, node.name, parts, node.span, node.type)];
	}

	/** The value of `node` when it is a boolean literal, parenthesised or not; null otherwise. */
	private static function constant(node: QueryNode, kinds: OperatorKinds): Null<Bool> {
		return if (node.kind == kinds.paren && node.children.length == 1)
			constant(node.children[0], kinds)
		else if (node.kind == kinds.boolLit)
			node.name == TRUE_TEXT
		else
			null;
	}

	/** Whether `fragment` occurs in `text` exactly once, overlapping occurrences counted. */
	private static function once(text: String, fragment: String): Bool {
		final at: Int = text.indexOf(fragment);
		return fragment != '' && at >= 0 && text.indexOf(fragment, at + 1) < 0;
	}

	private static function changedFiles(repo: String, base: String, tip: String): Array<String> {
		return Command.of(['git', '-C', repo, 'diff', '--name-only', base, tip])
			.run()
			.out.split('\n')
			.filter(f -> f != '');
	}

	/** The text of `file` at `rev`, null when the revision has none. */
	private static function blob(repo: String, rev: String, file: String): Null<String> {
		final shown: Result = Command.of(['git', '-C', repo, 'show', '$rev:$file']).run();
		return shown.ok ? shown.out : null;
	}

	private static function refuse(why: String): Int {
		Sys.stderr().writeString('dev mutation-arm --auto-list: $why\n');
		return 2;
	}

	/** The condition of `node` when it is a conditional or a condition loop. */
	private static function conditionOf(node: QueryNode, kinds: OperatorKinds): Null<QueryNode> {
		final kids: Array<QueryNode> = node.children;
		if (kids.length == 0) return null;
		return if (kinds.conditionFirst.contains(node.kind))
			kids[0]
		else if (kinds.conditionLast.contains(node.kind))
			kids[kids.length - 1]
		else
			null;
	}

	/** What `node` folds to when its condition or an operand of its junction is a boolean literal; null when it does not fold. */
	private static function foldConstant(node: QueryNode, kinds: OperatorKinds): Null<Array<QueryNode>> {
		final kids: Array<QueryNode> = node.children;
		final condition: Null<QueryNode> = conditionOf(node, kinds);
		final holds: Null<Bool> = condition == null ? null : constant(condition, kinds);
		if (holds != null && kinds.loops.contains(node.kind)) return if (holds)
			null
		else if (kinds.conditionLast.contains(node.kind))
			fold(kids[0], kinds)
		else
			[];
		if (holds != null && kids.length >= 2) return if (holds)
			fold(kids[1], kinds)
		else if (kids.length > 2)
			fold(kids[2], kinds)
		else
			[];
		if ((node.kind == kinds.and || node.kind == kinds.or) && kids.length == 2) {
			final neutral: Bool = node.kind == kinds.and;
			for (i in 0...2) switch constant(kids[i], kinds) {
				case null:
				case value if (value == neutral):
					return fold(kids[1 - i], kinds);
				case _:
					return fold(kids[i], kinds);
			}
		}
		return null;
	}

	/** The typing of `source`, parsed as `root`, through the index `typed` holds it in; null when the grammar types no operand. */
	private static function typingOf(plugin: HaxeQueryPlugin, typed: TypedSource, source: String, root: QueryNode): Null<OperandTyping> {
		final binder: Null<OperandBinder> = OperandBinder.forFile(plugin, typed.file, source, root, typed.index);
		final typeOf: Null<QueryNode -> Null<String>> = CheckScan.typeSourceResolver(source, plugin, root, typed.file, typed.index);
		return binder == null || typeOf == null ? null : { binder: binder, typeOf: typeOf, syntax: typed.index.typeSyntax };
	}

	/**
	 * The index the operators type a range's operands with, keyed by changed file: the project's resolution roots and libraries
	 * as `repo` holds them, each changed file read as `after` has it — the tip itself when `repo` stands at the tip.
	 */
	private static function typedAt(repo: String, after: Map<String, Null<String>>): Map<String, TypedSource> {
		final notes: Array<ConfigNote> = [];
		final config: LintConfig = LintConfig.discover(Path.addTrailingSlash(repo), notes);
		final changed: Map<String, String> = [
			for (file => text in after) if (text != null) FileIdentity.realPath(Path.join([repo, file])) => file
		];
		final keys: Map<String, String> = [];
		final disk: Array<SourceFile> = [];
		for (root in config.resolutionRoots()) EdgeDiff.collect(root, disk);
		final project: Array<SourceFile> = [];
		for (read in disk) {
			final file: Null<String> = changed[FileIdentity.realPath(read.file)];
			final text: Null<String> = file == null ? null : after[file];
			if (file != null) keys[file] = read.file;
			project.push(text == null ? read : { file: read.file, source: text });
		}
		for (file => text in after) if (text != null && !keys.exists(file)) {
			final key: String = Path.join([repo, file]);
			final source: String = text;
			keys[file] = key;
			project.push({ file: key, source: source });
		}
		final library: Array<SourceFile> = EdgeDiff.libraryOf(config, project);
		final index: SymbolIndex = IndexScope.over(project.concat(library), new HaxeQueryPlugin(), library.map(f -> f.file));
		return [ for (file => key in keys) file => { file: key, index: index } ];
	}

}
