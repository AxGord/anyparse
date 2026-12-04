package anyparse.check.haxe.loops;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.GroupedFix;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.haxe.expressions.CompareFunctions;
import anyparse.check.scan.OperatorSelection;
import anyparse.query.Constructs;
import anyparse.query.IndexScope;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeRefPrinter;

/** The kinds `PreferDistinct` reads, every one from the grammar's `RefShape`. */
private typedef Seams = {
	final localDeclKinds: Array<String>;
	final arrayLiteralKind: String;
	final forStmtKind: String;
	final ifKinds: Array<String>;
	final notKind: String;
	final parenKind: Null<String>;
	final callKind: String;
	final fieldAccessKind: String;
	final exprStmtKind: String;
	final blockStmtKind: String;
	final identKind: String;
	final interpIdentKind: Null<String>;
	final lambdaKinds: Array<String>;
	final paramKinds: Array<String>;
	final eqKind: String;
	final opaqueKinds: Array<String>;
	final arrayTypeNames: Array<String>;
}

/** A fresh empty array local and the loop after it that pushes only what the array does not hold yet. */
private typedef Dedup = {

	final name: String;
	final binder: String;
	final iterable: QueryNode;
	final whole: Span;
	final init: Span;
	final removed: Span;

	/** The pushed expression of the binder, when the loop pushes one and not the element itself. */
	final mapped: Null<Span>;

	/** The binder's side of the `exists` guard's equality, when the loop compares keys. */
	final key: Null<Span>;

	/** The `exists` guard's equality itself, when the loop compares keys: the fix needs its operator to be the built-in one. */
	final eq: Null<QueryNode>;

}

/** What a loop `for (binder in iterable) if (!out.method(probe)) out.push(pushed)` holds. */
private typedef Fill = {
	final binder: String;
	final iterable: QueryNode;
	final method: String;
	final probe: QueryNode;
	final pushed: QueryNode;
}

/** A static function the fix calls: its type's path and its own name. */
private typedef Helper = { final typePath: String; final member: String; }

/** The helpers one config chain names, why a default one is missing, and the errors of a named one. */
private typedef Helpers = { final named: Map<String, Helper>; final missing: Map<String, String>; final problems: Array<String>; }

/**
 * Flags a fresh empty array local filled by the loop right after it with only what it does not hold yet, an
 * order-preserving dedup that is quadratic as written: `final out = []; for (x in xs) if (!out.contains(x)) out.push(x);`
 * (also `out.push(e)` guarded by `!out.contains(e)` for one expression `e` of `x`), or
 * `if (!out.exists(k -> key(k) == key(x))) out.push(x)` where both sides apply the same key. `Info`.
 *
 * `--fix` keeps the declaration, replaces its `[]` with the helper's call and drops the loop: `distinct(xs)`,
 * `distinct(xs.map(x -> e))`, or `distinctBy(xs, x -> key(x))`. The options `distinct` and `distinctBy` name the
 * helpers (`"a.b.C.fn"`), each a public static function the resolution index declares; an unset one is
 * `anyparse.util.Arrays.distinct` / `distinctBy`, and where the index declares none the finding carries no fix. A named
 * path the index cannot find is a configuration error that stops the rule on the files it governs.
 *
 * The loop body must be exactly that one `if` with no `else`, the guard and the push on the same expression, and the
 * array mentioned nowhere else in the loop, its iterable included. A fix also needs an iterable not resolved to another
 * type than an `Array` (`RefShape.arrayTypeNames`), no comment from the `[]` to the loop's end, and for `exists` a `==`
 * proven the built-in one (`OperatorSelection`): the helper compares keys through a map or `Array.contains`, which never
 * run an overload, while the guard written `key(k) == key(x)` does. `RiskyFix`: the helper evaluates the pushed
 * expression or the key once per element where the loop evaluated it twice, and a lambda loses the null-safety narrowing
 * of a mutable local it captures. `DefaultOff`.
 */
@:nullSafety(Strict)
final class PreferDistinct extends HaxeRule implements DefaultOff implements RiskyFix implements ConfigAware implements OptionKeyed
		implements GroupedFix {

	private static inline final RULE_ID: String = 'prefer-distinct';
	private static final DISTINCT: String = 'distinct';
	private static final DISTINCT_BY: String = 'distinctBy';
	private static final DEFAULT_OWNER: String = 'anyparse.util.Arrays';
	private static final CONTAINS_METHOD: String = 'contains';
	private static final EXISTS_METHOD: String = 'exists';
	private static final PUSH_METHOD: String = 'push';
	private static final MAP_METHOD: String = 'map';
	private static final PUBLIC_VISIBILITY: String = 'public';

	/** The linter's per-file config resolver (`distinct`, `distinctBy`), or null to read each file's chain from disk. */
	private var _resolveConfig: Null<(String) -> LintConfig> = null;

	public function new() {
		super(
			RULE_ID, 'a fresh array filled by a loop that pushes only what it does not hold yet, replaceable with distinct(xs)',
			RuleCategory.Loops
		);
	}

	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_resolveConfig = resolve;
	}

	public function acceptedOptions(): Array<String> {
		return [DISTINCT, DISTINCT_BY];
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final index: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex(files, plugin);
		final problems: Array<ConfigProblem> = [];
		final selection: Null<OperatorSelection> = OperatorSelection.of(plugin, files);
		final found: Array<Violation> = RunScan.collectWith(files, plugin, readSeams(plugin), (entry, tree, seams, out) -> {
			final dedups: Array<Dedup> = matches(tree, seams);
			if (dedups.length == 0) return;
			final helpers: Helpers = helpersOf(entry.file, index);
			if (CompareFunctions.stopsOn(problems, helpers.problems, entry.file, this, _resolveConfig)) return;
			final proof: (Dedup) -> Null<String> = fixProof(tree, entry.file, entry.source, seams, plugin, index, helpers, selection);
			for (d in dedups) {
				final noFix: Null<String> = proof(d);
				final remedy: String = noFix == null ? helperName(d) : '${helperName(d)}; no fix, $noFix';
				out.push({
					file: entry.file,
					span: d.whole,
					rule: RULE_ID,
					severity: Severity.Info,
					declineReason: noFix,
					message: '`${d.name}` keeps the elements its loop has not pushed yet, an order-preserving dedup: $remedy'
				});
			}
		});
		return found.concat(CompareFunctions.problemViolations(problems, RULE_ID));
	}

	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return fixGrouped(source, violations, plugin, index).map(edit -> { span: edit.span, text: edit.text });
	}

	/** Replace each flagged `[]` with the helper's call and drop its loop; the helper's import rides with its edits. */
	public function fixGrouped(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<GroupedEdit> {
		final at: Null<FixScope> = RunScan.fixScope(plugin, source, violations, RULE_ID, index);
		final seams: Null<Seams> = readSeams(plugin);
		final build: Null<Constructs> = plugin.constructs();
		if (at == null || seams == null || build == null) return [];
		final tree: QueryNode = at.tree;
		final file: String = at.file;
		final scope: () -> Null<SymbolIndex> = at.scope;
		final helpers: Helpers = helpersOf(file, scope);
		if (helpers.problems.length > 0) return [];
		final wanted: Array<String> = RunScan.spanKeys(at.sites);
		final selection: Null<OperatorSelection> = OperatorSelection.of(plugin, [{ file: file, source: source }], index);
		final proof: (Dedup) -> Null<String> = fixProof(tree, file, source, seams, plugin, scope, helpers, selection);
		final printer: TypeRefPrinter = TypeRefPrinter.forFile(
			file, source, tree, RunScan.typeInfoOf(plugin)?.importMap(source, file) ?? [], plugin, scope()
		);
		final calls: Array<{ d: Dedup, helper: Helper, call: Built }> = [];
		for (d in matches(tree, seams)) {
			final helper: Null<Helper> = helpers.named[helperName(d)];
			if (helper == null || !wanted.contains(spanKey(d.whole)) || proof(d) != null) continue;
			final call: Null<Built> = callOf(d, helper, printer.print(helper.typePath).text, source, build);
			if (call != null) calls.push({ d: d, helper: helper, call: call });
		}
		final imports: ImportGroups = printer.importGroups();
		final edits: Array<GroupedEdit> = [];
		for (c in calls) {
			final group: Null<Int> = imports.groupOf(c.helper.typePath);
			edits.push({ span: c.d.init, text: c.call.text, group: group });
			edits.push({ span: c.d.removed, text: '', group: group });
		}
		return edits.concat(imports.edits);
	}

	/** The helpers the config chain of `file` names (or the defaults), each checked against the resolution index. */
	private function helpersOf(file: String, index: () -> Null<SymbolIndex>): Helpers {
		final config: LintConfig = LintConfig.resolveWith(_resolveConfig, file);
		final problems: Array<String> = [];
		final found: Map<String, Helper> = [];
		final missing: Map<String, String> = [];
		for (name in [DISTINCT, DISTINCT_BY]) {
			final named: Null<String> = config.stringOption(RULE_ID, name);
			final path: String = named ?? '$DEFAULT_OWNER.$name';
			final why: Array<String> = [];
			final at: Null<NamedMembers> = CompareFunctions.membersAt(name, path, index, why);
			if (at != null && !at.found.exists(m -> m.isStatic && m.visibility == PUBLIC_VISIBILITY))
				why.push('$name: "$path" is not a public static function');
			if (at != null && why.length == 0)
				found.set(name, { typePath: at.typePath, member: at.member });
			else if (named == null)
				missing[name] = why.join('; ');
			else
				for (w in why) problems.push(w);
		}
		return { named: found, missing: missing, problems: problems };
	}

	/** The reason a matched loop gets no fix, or null when it gets one. */
	private static function fixProof(
		tree: QueryNode, file: String, source: String, s: Seams, plugin: GrammarPlugin, index: () -> Null<SymbolIndex>, helpers: Helpers,
		selection: Null<OperatorSelection>
	): (Dedup) -> Null<String> {
		final regions: () -> Array<LexRegion> = ElementSpan.lazyRegions(source, plugin);
		var nominal: Null<(QueryNode) -> Null<String>> = null;
		var resolved: Bool = false;
		return d -> {
			final name: String = helperName(d);
			if (!helpers.named.exists(name)) return helpers.missing[name] ?? 'no $name helper resolves';
			if (!resolved) {
				resolved = true;
				nominal = CheckScan.typeNominalResolver(source, plugin, tree, file, index(), true);
			}
			final types: Null<(QueryNode) -> Null<String>> = nominal;
			final type: Null<String> = types == null ? null : types(d.iterable);
			// An iterable whose type does not resolve is offered the fix: it is risky, so a compiler verifies it before it lands.
			if (type != null && !s.arrayTypeNames.contains(type)) return 'the iterable is a $type, not an Array';
			final eq: Null<QueryNode> = d.eq;
			final eqNoFix: Null<String> = eq == null ? null : overloadedEq(eq, s.eqKind, selection, file, source, tree);
			if (eqNoFix != null) return eqNoFix;
			final region: Span = new Span(d.init.from, d.removed.to);
			return CheckScan.regionHoldsComment(regions, region, []) ? 'a comment inside the loop would be lost' : null;
		};
	}

	/** Every dedup under `tree`: a declaration and the statement right after it in one statement list. */
	private static function matches(tree: QueryNode, s: Seams): Array<Dedup> {
		final out: Array<Dedup> = [];
		function walk(node: QueryNode): Void {
			if (s.opaqueKinds.contains(node.kind)) return;
			final kids: Array<QueryNode> = node.children;
			for (i in 1...kids.length) {
				final d: Null<Dedup> = dedupOf(kids[i - 1], kids[i], s);
				if (d != null) out.push(d);
			}
			for (c in kids) walk(c);
		}
		walk(tree);
		return out;
	}

	/** The dedup `decl` and `loop` spell, or null when they are anything else. */
	private static function dedupOf(decl: QueryNode, loop: QueryNode, s: Seams): Null<Dedup> {
		final name: Null<String> = freshArrayName(decl, s);
		final fill: Null<Fill> = name == null ? null : fillOf(loop, name, s);
		final declSpan: Null<Span> = decl.span;
		final initSpan: Null<Span> = decl.children[0]?.span;
		final loopSpan: Null<Span> = loop.span;
		if (name == null || fill == null || declSpan == null || initSpan == null || loopSpan == null) return null;
		final elementPushed: Bool = fill.pushed.kind == s.identKind && fill.pushed.name == fill.binder;
		final sameValue: Bool = fill.method == CONTAINS_METHOD
			&& mentions(fill.pushed, fill.binder, s)
			&& sameUnder(fill.probe, fill.pushed, fill.binder, fill.binder, s);
		final mapped: Null<Span> = sameValue && !elementPushed ? fill.pushed.span : null;
		final keyed: Null<{ key: Span, eq: QueryNode }> = fill.method == EXISTS_METHOD && elementPushed
			? keyOf(fill.probe, fill.binder, s)
			: null;
		return !(sameValue && elementPushed) && mapped == null && keyed == null ? null : {
			name: name,
			binder: fill.binder,
			iterable: fill.iterable,
			whole: new Span(declSpan.from, loopSpan.to),
			init: initSpan,
			removed: new Span(declSpan.to, loopSpan.to),
			mapped: mapped,
			key: keyed?.key,
			eq: keyed?.eq
		};
	}

	/**
	 * The span of the binder's side of `k -> keyOf(k) == keyOf(binder)` (either order) and the equality itself, or null
	 * unless both sides apply the same key, one to the parameter alone and the other to the binder alone.
	 */
	private static function keyOf(fn: QueryNode, binder: String, s: Seams): Null<{ key: Span, eq: QueryNode }> {
		if (!s.lambdaKinds.contains(fn.kind) || fn.children.length != 2) return null;
		final param: QueryNode = fn.children[0];
		final k: Null<String> = param.name;
		if (!s.paramKinds.contains(param.kind) || k == null || k == binder) return null;
		final eq: QueryNode = peel(fn.children[1], s);
		if (eq.kind != s.eqKind || eq.children.length != 2) return null;
		final left: QueryNode = eq.children[0];
		final right: QueryNode = eq.children[1];
		final paramLeft: Bool = mentions(left, k, s);
		final paramSide: QueryNode = paramLeft ? left : right;
		final binderSide: QueryNode = paramLeft ? right : left;
		final keySpan: Null<Span> = binderSide.span;
		return keySpan == null
			|| !mentions(paramSide, k, s)
			|| mentions(paramSide, binder, s)
			|| !mentions(binderSide, binder, s)
			|| mentions(binderSide, k, s)
			|| !sameUnder(paramSide, binderSide, k, binder, s)
			? null
			: { key: keySpan, eq: eq };
	}

	/** The call that replaces the `[]`: the helper over the iterable, mapped first or given the key as a lambda. */
	private static function callOf(d: Dedup, helper: Helper, owner: String, source: String, build: Constructs): Null<Built> {
		final iterSpan: Null<Span> = d.iterable.span;
		final iterable: Null<Built> = iterSpan == null ? null : build.copied(source, iterSpan, Expression);
		final mappedSpan: Null<Span> = d.mapped;
		final keySpan: Null<Span> = d.key;
		final arg: Null<Built> = iterable == null || mappedSpan == null
			? iterable
			: lambdaCall(build, build.qualified(iterable, MAP_METHOD), d.binder, source, mappedSpan, []);
		if (arg == null) return null;
		final typeRef: Null<Built> = build.typeRef(owner);
		final callee: Null<Built> = typeRef == null ? null : build.qualified(typeRef, helper.member);
		if (callee == null) return null;
		return keySpan == null ? build.call(callee, [arg]) : lambdaCall(build, callee, d.binder, source, keySpan, [arg]);
	}

	/** `callee(lead…, binder -> <the source at body>)`, or null when the grammar builds no part of it. */
	private static function lambdaCall(
		build: Constructs, callee: Null<Built>, binder: String, source: String, body: Span, lead: Array<Built>
	): Null<Built> {
		final copied: Null<Built> = build.copied(source, body, Expression);
		final fn: Null<Built> = copied == null ? null : build.lambda([binder], copied);
		return callee == null || fn == null ? null : build.call(callee, lead.concat([fn]));
	}

	/** `{ method, arg }` of `name.method(arg)`, or null for any other node. */
	private static function receiverCall(node: QueryNode, name: String, s: Seams): Null<{ method: String, arg: QueryNode }> {
		if (node.kind != s.callKind || node.children.length != 2) return null;
		final callee: QueryNode = node.children[0];
		final method: Null<String> = callee.name;
		if (callee.kind != s.fieldAccessKind || method == null || callee.children.length != 1) return null;
		final receiver: QueryNode = callee.children[0];
		return receiver.kind == s.identKind && receiver.name == name ? { method: method, arg: node.children[1] } : null;
	}

	/**
	 * Whether `a` and `b` are one expression once `aName` in `a` is read as `bName`: same kinds, names and shape. An opaque
	 * node answers false, since its text is not in the tree.
	 */
	private static function sameUnder(a: QueryNode, b: QueryNode, aName: String, bName: String, s: Seams): Bool {
		if (a.kind != b.kind || a.children.length != b.children.length || s.opaqueKinds.contains(a.kind)) return false;
		final renamed: Bool = a.kind == s.identKind && a.name == aName;
		if (renamed ? b.name != bName : a.name != b.name) return false;
		for (i => c in a.children) if (!sameUnder(c, b.children[i], aName, bName, s)) return false;
		return true;
	}

	/** Whether `node` may read `name`; an opaque node answers true. */
	private static function mentions(node: QueryNode, name: String, s: Seams): Bool {
		return s.opaqueKinds.contains(node.kind)
			|| (node.name == name && (node.kind == s.identKind || node.kind == s.interpIdentKind))
			|| node.children.exists(c -> mentions(c, name, s));
	}

	/** The one statement a block of one statement holds, through nested blocks; any other node as it is. */
	private static function sole(node: QueryNode, s: Seams): QueryNode {
		return node.kind == s.blockStmtKind && node.children.length == 1 ? sole(node.children[0], s) : node;
	}

	/** `node` without its enclosing parentheses. */
	private static function peel(node: QueryNode, s: Seams): QueryNode {
		return node.kind == s.parenKind && node.children.length == 1 ? peel(node.children[0], s) : node;
	}

	private static function helperName(d: Dedup): String {
		return d.key == null ? DISTINCT : DISTINCT_BY;
	}

	private static function spanKey(span: Span): String {
		return '${span.from}:${span.to}';
	}

	private static function readSeams(plugin: GrammarPlugin): Null<Seams> {
		final shape: RefShape = plugin.refShape();
		final arrayLiteralKind: Null<String> = shape.arrayLiteralKind;
		final forStmtKind: Null<String> = shape.forStmtKind;
		final notKind: Null<String> = shape.notKind;
		final callKind: Null<String> = shape.callKind;
		final fieldAccessKind: Null<String> = shape.fieldAccessKind;
		final exprStmtKind: Null<String> = shape.exprStatementKind;
		final blockStmtKind: Null<String> = shape.blockStmtKind;
		final eqKind: Null<String> = shape.eqKind;
		final arrayTypeNames: Null<Array<String>> = shape.arrayTypeNames;
		return arrayLiteralKind == null || forStmtKind == null || notKind == null || callKind == null || fieldAccessKind == null
			|| exprStmtKind == null || blockStmtKind == null || eqKind == null || arrayTypeNames == null
			? null
			: {
				localDeclKinds: shape.localDeclKinds ?? [],
				arrayLiteralKind: arrayLiteralKind,
				forStmtKind: forStmtKind,
				ifKinds: shape.ifStatementKinds ?? [],
				notKind: notKind,
				parenKind: shape.parenKind,
				callKind: callKind,
				fieldAccessKind: fieldAccessKind,
				exprStmtKind: exprStmtKind,
				blockStmtKind: blockStmtKind,
				identKind: shape.identKind,
				interpIdentKind: shape.stringInterpIdentKind,
				lambdaKinds: shape.lambdaKinds ?? [],
				paramKinds: shape.paramKinds ?? [],
				eqKind: eqKind,
				opaqueKinds: shape.opaqueKinds ?? [],
				arrayTypeNames: arrayTypeNames
			};
	}

	/** The name `decl` declares when it is a local initialised by an empty array literal, else null. */
	private static function freshArrayName(decl: QueryNode, s: Seams): Null<String> {
		final init: Null<QueryNode> = decl.children.length == 1 ? decl.children[0] : null;
		return s.localDeclKinds.contains(decl.kind) && init != null && init.kind == s.arrayLiteralKind && init.children.length == 0
			? decl.name : null;
	}

	/**
	 * What `loop` holds when it is `for (x in xs) if (!name.m(probe)) name.push(v)` and reads `name` nowhere else. The pushed
	 * value needs no scan of its own: a `contains` guard must spell it, and the `exists` form pushes the binder.
	 */
	private static function fillOf(loop: QueryNode, name: String, s: Seams): Null<Fill> {
		final binder: Null<String> = loop.name;
		if (binder == null || loop.kind != s.forStmtKind || loop.children.length != 2) return null;
		final branch: QueryNode = sole(loop.children[1], s);
		if (!s.ifKinds.contains(branch.kind) || branch.children.length != 2) return null;
		final guard: QueryNode = peel(branch.children[0], s);
		final probe: Null<{ method: String, arg: QueryNode }> = guard.kind == s.notKind && guard.children.length == 1
			? receiverCall(peel(guard.children[0], s), name, s)
			: null;
		final pushed: Null<QueryNode> = pushOf(sole(branch.children[1], s), name, s);
		if (probe == null || pushed == null) return null;
		final iterable: QueryNode = loop.children[0];
		return mentions(iterable, name, s) || mentions(probe.arg, name, s) ? null : {
			binder: binder,
			iterable: iterable,
			method: probe.method,
			probe: probe.arg,
			pushed: pushed
		};
	}

	/** The value `stmt` pushes when it is the statement `name.push(value)`, else null. */
	private static function pushOf(stmt: QueryNode, name: String, s: Seams): Null<QueryNode> {
		final call: Null<{ method: String, arg: QueryNode }> = stmt.kind == s.exprStmtKind && stmt.children.length == 1
			? receiverCall(stmt.children[0], name, s)
			: null;
		return call == null || call.method != PUSH_METHOD ? null : call.arg;
	}

	/**
	 * Why the `exists` guard's `==` may not be the built-in one, or null when it provably is: the helper compares keys through a
	 * map or `Array.contains`, neither of which runs an operator overload, so the fix would keep elements the loop dropped.
	 */
	private static function overloadedEq(
		eq: QueryNode, kind: String, selection: Null<OperatorSelection>, file: String, source: String, tree: QueryNode
	): Null<String> {
		if (selection == null || !selection.declared([kind])) return null;
		return switch selection.verdictFor(eq, [kind], selection.typingFor(file, source, tree)) {
			case Builtin: null;
			case Overloaded(type): 'the key\'s == is the overload $type declares, which the helper would not run';
			case Unproven: 'the key\'s == may be an overload, which the helper would not run';
		};
	}

}
