package anyparse.macro;

#if macro
import anyparse.core.ShapeTree;
import anyparse.ds.Set;
import anyparse.macro.MacroNames.simpleName;
import anyparse.util.Compare;
import haxe.macro.Context;
import haxe.macro.Expr;

using Lambda;

/** A generated layout-weight predicate: the rule it answers for and the name it answers under. */
typedef WeightEntry = {

	/** The type path of the rule the predicate takes. */
	final rule: String;

	/** The predicate's name on the marker class. */
	final name: String;

	/**
	 * The rules whose `@:weightSum` constructors the predicate sums; without it, it takes the heaviest. A sum tag on any
	 * other rule weighs as its `@:weight` declares, so one family's sum never leaks into another family's weight.
	 */
	@:optional
	final sums: Array<String>;

}

/**
 * The one answer to "how heavy is a node for layout, as its grammar declares it": from the weight tags of a grammar it
 * generates typed, per-mode weight predicates onto the `AstPredLowering` marker classes. It reads tags only and never
 * names a constructor; the grammar names the rules it wants answered.
 *
 * A node weighs the most of its own weight and its children's. Its own weight comes from:
 *
 *  - `@:weight(n)` on an enum — a weight rule whose untagged constructors weigh `n`;
 *  - `@:weight(n)` on a constructor — it weighs `n`; `@:weight(n, e)` — `e` while every list it holds is empty;
 *  - `@:weightAtRoot(n)` on a constructor — `n` only as the weighed node itself; nested in another weighed node it
 *    weighs nothing of its own, so a part's role on a line never leaks into the content of an enclosing one;
 *    `@:weightAtRoot(n, e)` — `e` while every list it holds is empty;
 *  - `@:weightThrough` on a one-argument constructor — as the weighed node it weighs as its argument would, so a
 *    wrap such as parentheses does not hide what it holds; nested, it weighs as its `@:weight` declares;
 *  - `@:weightSum(n[, floor])` on a constructor — in an ADDITIVE weight (a root whose entry names its rule in `sums`) it weighs
 *    `n` plus what its first argument weighs plus what each other argument weighs above `floor`, a list adding each
 *    element and a structure each field; any other weight reads its `@:weight`, so one grammar answers both.
 *
 * A rule without a tag weighs nothing of its own and passes its children's through; a structure takes no `@:weight`
 * (fatal), it weighs only what its fields do, and is a root only when it reaches a weighed rule. The tail of a declaration is
 * declared by `@:weightTail`: on a field or a one-argument constructor it names the child whose tail the node
 * carries, `@:weightTail(n)` on a constructor ends the path with `n`; nothing off that path carries a tail.
 */
class WeightLowering extends AstPredLowering {

	private static final WEIGHT_META: String = ':weight';
	private static final AT_ROOT_META: String = ':weightAtRoot';
	private static final TAIL_META: String = ':weightTail';

	/** The parameter a generated walk takes its cap by. */
	private static final CAP: String = 'cap';

	/** The parameter every generated weight function takes its node by. */
	private static final NODE: String = 'node';

	private static final THROUGH_META: String = ':weightThrough';
	private static final SUM_META: String = ':weightSum';

	/** The parameter a generated walk takes: the sum scope of the additive weight it serves, `0` for none. */
	private static final SUM_MODE: String = 'sumMode';

	/** For each rule, the sum scopes whose additive weight sums its `@:weightSum` constructors. */
	private final _sumModes: Map<String, Array<Int>> = [];

	/** The rules a weight walk visits: those that hold, or reach, a weighed constructor. */
	private final _weighing: Set<String> = new Set<String>();

	/** Counter behind the fresh local names of the function being generated. */
	private var _fresh: Int = 0;

	public function new(shape: ShapeBuilder.ShapeResult, mode: AstPredLowering.AstPredMode) {
		super(shape, mode);
		for (name => node in _shape.rules) if (isWeightRule(node)) _weighing.add(name);
		var changed: Bool = true;
		while (changed) {
			changed = false;
			for (name => node in _shape.rules) if (!_weighing.has(name) && refsOf(node).exists(ref -> _weighing.has(ref))) {
				_weighing.add(name);
				changed = true;
			}
		}
	}

	/**
	 * `<name>(node)` and `<name>UpTo(node, cap)` for every weight root, `<name>(node)` for every tail root, and the
	 * walkers behind them, typed in this lowering's mode.
	 */
	public function generate(roots: Array<WeightEntry>, tails: Array<WeightEntry>): Array<Field> {
		final fields: Array<Field> = [];
		final reach: Array<String> = [];
		for (root in roots) {
			final node: ShapeNode = ruleNode(root.rule);
			if (!isWeightRule(node) && !(node.kind == Seq && _weighing.has(root.rule)))
				Context.fatalError('WeightLowering: ${root.rule} carries no weight tag and reaches none', Context.currentPos());
			collectReach(root.rule, reach);
		}
		final max: Int = maxWeight(reach, [WEIGHT_META, AT_ROOT_META]);
		final walkMax: Int = maxWeight(reach, [WEIGHT_META]);
		for (i => root in roots) if (root.sums != null) for (rule in root.sums) {
			final modes: Array<Int> = _sumModes[rule] ?? (_sumModes[rule] = []);
			modes.push(i + 1);
		}
		for (i => root in roots) {
			fields.push(rootUpToField(root, root.sums == null ? 0 : i + 1, walkMax));
			fields.push(predField(
				root.name, [valueArg(NODE, root.rule)],
				macro : Int, macro $i{upToName(root.name)}($i{NODE}, $v{max}),
				'The layout weight of a node, as its grammar\'s weight tags declare it.'
			));
		}
		reach.sort(Compare.compareString);
		for (rule in reach) fields.push(walkField(rule));
		final tailRules: Array<String> = [];
		for (tail in tails) {
			if (!isTailRule(ruleNode(tail.rule)))
				Context.fatalError('WeightLowering: ${tail.rule} has no @:weightTail', Context.currentPos());
			collectTailRules(tail.rule, tailRules);
			fields.push(predField(
				tail.name, [valueArg(NODE, tail.rule)],
				macro : Int, macro $i{NODE} == null ? 0 : $i{tailName(tail.rule)}($i{NODE}),
				'What a declaration carries after its signature, along its grammar\'s `@:weightTail` path.'
			));
		}
		tailRules.sort(Compare.compareString);
		for (rule in tailRules) fields.push(tailField(rule));
		return fields;
	}

	/** Whether a rule declares a weight of its own: on the enum or on a constructor. A weight tag on a structure is fatal. */
	private function isWeightRule(node: ShapeNode): Bool {
		if (node.kind == Alt)
			return MetaInspect.hasMeta(node, WEIGHT_META) || node.children.exists(branch ->
				MetaInspect.hasMeta(branch, WEIGHT_META)
				|| MetaInspect.hasMeta(branch, AT_ROOT_META)
				|| MetaInspect.hasMeta(branch, SUM_META)
			);
		if (MetaInspect.hasMeta(node, WEIGHT_META))
			Context.fatalError('WeightLowering: a structure takes no @:weight, it weighs what its fields do', Context.currentPos());
		return false;
	}

	/** Whether a rule declares a hop of a tail path. */
	private function isTailRule(node: ShapeNode): Bool {
		return (node.kind == Alt || node.kind == Seq) && node.children.exists(child -> MetaInspect.hasMeta(child, TAIL_META));
	}

	private function ruleNode(rule: String): ShapeNode {
		return _shape.rules[rule] ?? Context.fatalError('WeightLowering: $rule is not a rule', Context.currentPos());
	}

	/** Every rule a node's own fields, arguments and list elements name, without entering those rules. */
	private function refsOf(node: ShapeNode): Array<String> {
		final out: Array<String> = [];
		function visit(n: ShapeNode): Void {
			if (n.kind == Ref) {
				final ref: String = n.annotations[AnnotationKeys.BASE_REF];
				if (_shape.rules.exists(ref) && !out.contains(ref)) out.push(ref);
			} else {
				for (child in n.children) visit(child);
			}
		}
		for (child in node.children) visit(child);
		return out;
	}

	/** `rule` and every weighing rule reachable from it, each once. */
	private function collectReach(rule: String, out: Array<String>): Void {
		if (out.contains(rule) || !_weighing.has(rule)) return;
		out.push(rule);
		for (ref in refsOf(ruleNode(rule))) collectReach(ref, out);
	}

	/** `rule` and every tail rule its `@:weightTail` hops name, each once. */
	private function collectTailRules(rule: String, out: Array<String>): Void {
		if (out.contains(rule)) return;
		final node: ShapeNode = ruleNode(rule);
		if (!isTailRule(node))
			Context.fatalError('WeightLowering: a @:weightTail hop reaches $rule, which declares none', Context.currentPos());
		out.push(rule);
		for (child in node.children) if (MetaInspect.hasMeta(child, TAIL_META)) {
			final hop: Null<ShapeNode> = node.kind == Seq ? child : tailArg(rule, child);
			if (hop != null) collectTailRules(refOf(rule, hop), out);
		}
	}

	/** The heaviest weight the `tags` declare over `rules` and their constructors. */
	private function maxWeight(rules: Array<String>, tags: Array<String>): Int {
		var max: Int = 0;
		function take(node: ShapeNode): Void {
			for (tag in tags) {
				final ints: Null<Array<Int>> = weightInts(node, tag);
				if (ints != null) for (n in ints) if (n > max) max = n;
			}
		}
		for (rule in rules) {
			final node: ShapeNode = ruleNode(rule);
			take(node);
			if (node.kind == Alt) for (branch in node.children) take(branch);
		}
		return max;
	}

	/** The integer arguments of a weight tag on `node`; `null` without one. A malformed tag is fatal. */
	private function weightInts(node: ShapeNode, tag: String): Null<Array<Int>> {
		if (!MetaInspect.hasMeta(node, tag)) return null;
		final ints: Null<Array<Int>> = MetaInspect.readMetaInts(node, tag);
		final arity: Int = ints == null ? -1 : ints.length;
		final ok: Bool = arity == 1 || arity == 2;
		if (ints == null || !ok) Context.fatalError('WeightLowering: malformed @$tag', Context.currentPos());
		return ints;
	}

	/**
	 * The bounded weight of a root: its `@:weightAtRoot` weight, or the most of it and its walk's; a `@:weightThrough`
	 * constructor weighs as the root its one argument is. The walk of a weight that takes the heaviest is bounded by
	 * `walkMax` as well as `cap`, since no node below the root weighs more than a `@:weight` tag declares; an additive
	 * walk sums past any tag, so only `cap` bounds it.
	 */
	private function rootUpToField(root: WeightEntry, sumMode: Int, walkMax: Int): Field {
		final node: ShapeNode = ruleNode(root.rule);
		final byWeight: Map<Int, Array<String>> = [];
		final cases: Array<Case> = [];
		if (node.kind == Alt) for (branch in node.children) {
			final ctor: String = branch.annotations[AnnotationKeys.BASE_CTOR];
			if (MetaInspect.hasMeta(branch, THROUGH_META)) {
				cases.push(throughCase(root, branch));
				continue;
			}
			final ints: Null<Array<Int>> = weightInts(branch, AT_ROOT_META);
			if (ints == null) continue;
			if (ints.length == 2) {
				final binds: Map<Int, String> = [];
				final empty: Expr = emptyTest(root.rule, branch, binds);
				cases.push(caseBind(root.rule, ctor, binds, macro $empty ? $v{ints[1]} : $v{ints[0]}));
				continue;
			}
			final group: Array<String> = byWeight[ints[0]] ?? (byWeight[ints[0]] = []);
			group.push(ctor);
		}
		for (n => ctors in byWeight) cases.push(caseOf(root.rule, ctors, macro $v{n}));
		final own: Expr = cases.length == 0 ? macro 0 : sw(ident(NODE), cases, macro 0);
		final walk: Expr = sumMode != 0
			? macro $i{walkName(root.rule)}($i{NODE}, $i{CAP}, $v{sumMode})
			: macro $i{walkName(root.rule)}($i{NODE}, $i{CAP} < $v{walkMax} ? $i{CAP} : $v{walkMax}, 0);
		final body: Expr = macro {
			if ($i{NODE} == null) return 0;
			var _w: Int = $own;
			if (_w < $i{CAP}) {
				final _c: Int = $walk;
				if (_c > _w) _w = _c;
			}
			_w > $i{CAP} ? $i{CAP} : _w;
		};
		return predField(
			upToName(root.name),
			[valueArg(NODE, root.rule), { name: CAP, type: macro : Int }],
			macro : Int, body, 'The layout weight of a node, no more than `cap`: the walk stops once it reaches it.'
		);
	}

	/** `_layoutWeight<Rule>(node, cap)`: the weight of a non-null node of `rule`, returned as soon as it reaches `cap`. */
	private function walkField(rule: String): Field {
		_fresh = 0;
		final node: ShapeNode = ruleNode(rule);
		final stmts: Array<Expr> = [macro var _w: Int = 0];
		switch node.kind {
			case Alt:
				stmts.push(altSwitch(rule, node));
			case Seq:
				for (child in node.children)
					for (s in fold(rule, child, field(ident(NODE), child.annotations[AnnotationKeys.BASE_FIELD_NAME]))) stmts.push(s);
			case _:
				Context.fatalError('WeightLowering: $rule is neither an enum nor a structure', Context.currentPos());
		}
		stmts.push(macro _w);
		return predField(walkName(rule), [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Int, macro $b{stmts}, 'The layout weight of a `${simpleName(rule)}` node, returned once it reaches `cap`.');
	}

	/**
	 * The `switch` setting `_w` for each constructor of an enum rule: its own weight, then its children's; in an additive
	 * walk a `@:weightSum` constructor sums instead.
	 */
	private function altSwitch(rule: String, node: ShapeNode): Expr {
		final typeInts: Null<Array<Int>> = weightInts(node, WEIGHT_META);
		final cases: Array<Case> = [];
		final plain: Map<Int, Array<String>> = [];
		var covered: Int = 0;
		for (branch in node.children) {
			final ctor: String = branch.annotations[AnnotationKeys.BASE_CTOR];
			final ints: Null<Array<Int>> = weightInts(branch, WEIGHT_META) ?? typeInts;
			final weight: Int = ints == null ? 0 : ints[0];
			final binds: Map<Int, String> = [];
			final stmts: Array<Expr> = ownWeight(rule, branch, ints, binds);
			for (i => arg in branch.children) {
				final folded: Array<Expr> = fold(rule, arg, ident('_a$i'));
				if (folded.length == 0) continue;
				binds[i] = '_a$i';
				for (s in folded) stmts.push(s);
			}
			final summed: Null<Expr> = summedBody(rule, branch, binds, stmts);
			if (stmts.length == 0 && summed == null) continue;
			covered++;
			if (summed != null) {
				cases.push(caseBind(rule, ctor, binds, summed));
			} else if (binds.empty() && stmts.length == 2 && (ints == null || ints.length == 1)) {
				final group: Array<String> = plain[weight] ?? (plain[weight] = []);
				group.push(ctor);
			} else {
				cases.push(caseBind(rule, ctor, binds, macro $b{stmts}));
			}
		}
		for (n => ctors in plain) cases.push(caseOf(
			rule, ctors, macro {
				_w = $v{n};
				if (_w >= $i{CAP}) return _w;
			}
		));
		return { expr: ESwitch(ident(NODE), cases, covered == node.children.length ? null : macro {}), pos: Context.currentPos() };
	}

	/**
	 * Whether every list a constructor holds is empty — a list argument, or a list field of a structure argument. It
	 * names the arguments it reads in `binds`.
	 */
	private function emptyTest(rule: String, branch: ShapeNode, binds: Map<Int, String>): Expr {
		final tests: Array<Expr> = [];
		for (i => arg in branch.children) {
			final name: String = '_a$i';
			if (arg.kind == Star) {
				tests.push(lengthIsZero(arg, ident(name)));
				binds[i] = name;
			} else if (arg.kind == Ref) {
				final target: Null<ShapeNode> = _shape.rules[arg.annotations[AnnotationKeys.BASE_REF]];
				if (target == null || target.kind != Seq) continue;
				for (f in target.children) if (f.kind == Star) {
					tests.push(lengthIsZero(f, field(ident(name), f.annotations[AnnotationKeys.BASE_FIELD_NAME])));
					binds[i] = name;
				}
			}
		}
		if (tests.length == 0)
			Context.fatalError(
				'WeightLowering: $rule.${branch.annotations[AnnotationKeys.BASE_CTOR]} weighs an empty list it does not hold',
				Context.currentPos()
			);
		return tests.fold((t, acc) -> macro $acc && $t, macro true);
	}

	/** The statements setting `_w` to a constructor's own weight `ints` (`null`: none), returning once it reaches `cap`. */
	private function ownWeight(rule: String, branch: ShapeNode, ints: Null<Array<Int>>, binds: Map<Int, String>): Array<Expr> {
		if (ints == null || (ints[0] <= 0 && ints.length == 1)) return [];
		var own: Expr = macro $v{ints[0]};
		if (ints.length == 2) {
			final empty: Expr = emptyTest(rule, branch, binds);
			own = macro $empty ? $v{ints[1]} : $own;
		}
		return [macro _w = $own, macro if (_w >= $i{CAP}) return _w];
	}

	/** `<list>.length == 0` over a list that is never null. */
	private function lengthIsZero(star: ShapeNode, list: Expr): Expr {
		if (star.annotations[AnnotationKeys.BASE_OPTIONAL] == true)
			Context.fatalError('WeightLowering: an empty-list weight over an optional list', Context.currentPos());
		return macro $list.length == 0;
	}

	/**
	 * The statements folding the weight of the child `child` of `owner`, whose value is `value`, into `_w`, returning
	 * once it reaches `cap`. A child that reaches no weighed rule folds nothing.
	 */
	private function fold(owner: String, child: ShapeNode, value: Expr): Array<Expr> {
		return switch child.kind {
			case Ref:
				final ref: String = child.annotations[AnnotationKeys.BASE_REF];
				if (!_weighing.has(ref)) return [];
				final local: String = fresh('_v');
				final call: Expr = walkCall(ref, ident(local));
				final take: Expr = macro {
					final _c: Int = $call;
					if (_c > _w) {
						_w = _c;
						if (_w >= $i{CAP}) return _w;
					}
				};
				[
					finalVar(local, value),
					child.annotations[AnnotationKeys.BASE_OPTIONAL] == true ? macro if ($i{local} != null) $take : take
				];
			case Star:
				final elem: ShapeNode = child.children[0];
				final item: String = fresh('_e');
				final inner: Array<Expr> = fold(
					owner, elem, starWrapped(owner, child) ? field(ident(item), PairedShapeLowering.ENVELOPE_FIELD) : ident(item)
				);
				if (inner.length == 0) return [];
				final list: String = fresh('_l');
				final loop: Expr = macro for ($i{item} in $i{list}) $b{inner};
				[
					finalVar(list, value),
					child.annotations[AnnotationKeys.BASE_OPTIONAL] == true ? macro if ($i{list} != null) $loop : loop
				];
			case _: [];
		};
	}

	/** `_layoutTail<Rule>(node)`: the tail a non-null node of `rule` carries along its `@:weightTail` hops. */
	private function tailField(rule: String): Field {
		final node: ShapeNode = ruleNode(rule);
		final body: Expr = switch node.kind {
			case Seq:
				final hops: Array<ShapeNode> = node.children.filter(c -> MetaInspect.hasMeta(c, TAIL_META));
				if (hops.length != 1)
					Context.fatalError('WeightLowering: $rule declares ${hops.length} @:weightTail fields', Context.currentPos());
				tailOf(rule, hops[0], field(ident(NODE), hops[0].annotations[AnnotationKeys.BASE_FIELD_NAME]));
			case _:
				final cases: Array<Case> = [];
				for (branch in node.children) if (MetaInspect.hasMeta(branch, TAIL_META)) {
					final ctor: String = branch.annotations[AnnotationKeys.BASE_CTOR];
					final arg: Null<ShapeNode> = tailArg(rule, branch);
					if (arg == null) {
						final ints: Null<Array<Int>> = MetaInspect.readMetaInts(branch, TAIL_META);
						cases.push(caseOf(rule, [ctor], macro $v{ints == null ? 0 : ints[0]}));
					} else {
						cases.push(caseBind(rule, ctor, [0 => '_a0'], tailOf(rule, arg, macro _a0)));
					}
				}
				sw(ident(NODE), cases, macro 0);
		};
		return predField(
			tailName(rule), [bareArg(NODE, rule)],
			macro : Int, body, 'What a `${simpleName(rule)}` node carries after its signature, along its `@:weightTail` hops.'
		);
	}

	/** The tail of the hop `hop` of `rule`, whose value is `value`: `0` for an absent optional child. */
	private function tailOf(rule: String, hop: ShapeNode, value: Expr): Expr {
		final call: Expr = { expr: ECall(ident(tailName(refOf(rule, hop))), [macro _t]), pos: Context.currentPos() };
		return hop.annotations[AnnotationKeys.BASE_OPTIONAL] == true
			? macro {
				final _t = $value;
				_t == null ? 0 : $call;
			}
			: macro {
				final _t = $value;
				$call;
			};
	}

	/**
	 * The one argument a tagged constructor passes its tail through, or `null` when its tag ends the path with a
	 * number. A bare tag on a constructor that holds anything but one rule is fatal.
	 */
	private function tailArg(rule: String, branch: ShapeNode): Null<ShapeNode> {
		final ints: Array<Int> = MetaInspect.readMetaInts(branch, TAIL_META) ?? Context.fatalError(
			'WeightLowering: malformed @:weightTail in $rule', Context.currentPos()
		);
		if (ints.length > 1) Context.fatalError('WeightLowering: @:weightTail in $rule takes at most one weight', Context.currentPos());
		if (ints.length == 1) return null;
		if (branch.children.length != 1)
			Context.fatalError('WeightLowering: a bare @:weightTail constructor of $rule holds one rule', Context.currentPos());
		return branch.children[0];
	}

	/** The rule a tail hop names; a hop through a list or a primitive is fatal. */
	private function refOf(rule: String, hop: ShapeNode): String {
		if (hop.kind != Ref) Context.fatalError('WeightLowering: a @:weightTail hop of $rule is not a rule', Context.currentPos());
		return hop.annotations[AnnotationKeys.BASE_REF];
	}

	private function fresh(prefix: String): String {
		return '$prefix${_fresh++}';
	}

	private function finalVar(name: String, value: Expr): Expr {
		return {
			expr: EVars([{
				name: name,
				type: null,
				expr: value,
				isFinal: true
			}]),
			pos: Context.currentPos()
		};
	}

	/** `case Ctor(_a0): return <root>UpTo(_a0, cap)` for a `@:weightThrough` constructor, whose one argument is a root node. */
	private function throughCase(root: WeightEntry, branch: ShapeNode): Case {
		final ctor: String = branch.annotations[AnnotationKeys.BASE_CTOR];
		final arg: Null<ShapeNode> = branch.children.length == 1 ? branch.children[0] : null;
		if (arg == null || arg.kind != Ref || arg.annotations[AnnotationKeys.BASE_REF] != root.rule)
			Context.fatalError(
				'WeightLowering: @$THROUGH_META on ${root.rule}.$ctor needs one ${root.rule} argument', Context.currentPos()
			);
		final call: Expr = { expr: ECall(ident(upToName(root.name)), [macro _a0, ident(CAP)]), pos: Context.currentPos() };
		return caseBind(root.rule, ctor, [0 => '_a0'], macro return $call);
	}

	/**
	 * The statements setting `_w`, in an additive walk, to what a `@:weightSum(n[, floor])` constructor weighs: `n`, plus
	 * its first argument's weight, plus each other argument's weight that is above `floor` (`0` without one), returning
	 * once it reaches `cap`. It names the arguments it reads in `binds`.
	 */
	private function sumWeight(rule: String, branch: ShapeNode, ints: Array<Int>, binds: Map<Int, String>): Array<Expr> {
		final floor: Int = ints.length == 2 ? ints[1] : 0;
		final stmts: Array<Expr> = ints[0] > 0 ? [macro _w = $v{ints[0]}] : [];
		for (i => arg in branch.children) {
			final name: String = '_a$i';
			final gated: Bool = i > 0 && floor > 0;
			final acc: String = gated ? fresh('_s') : '_w';
			final added: Array<Expr> = sumInto(rule, arg, ident(name), acc, !gated, []);
			if (added.length == 0) continue;
			binds[i] = name;
			if (!gated) {
				for (s in added) stmts.push(s);
				continue;
			}
			stmts.push({ expr: EVars([{ name: acc, type: macro : Int, expr: macro 0 }]), pos: Context.currentPos() });
			for (s in added) stmts.push(s);
			stmts.push(macro if ($i{acc} > $v{floor}) {
				_w += $i{acc};
				if (_w >= $i{CAP}) return _w;
			});
		}
		if (stmts.length == 0)
			Context.fatalError(
				'WeightLowering: @$SUM_META on $rule.${branch.annotations[AnnotationKeys.BASE_CTOR]} sums nothing', Context.currentPos()
			);
		return stmts;
	}

	/**
	 * The statements adding to `acc` what the child `child` of `owner`, whose value is `value`, weighs in an additive walk:
	 * a list adds each element, a structure each field and a rule its walk; with `exit`, returning once `acc` reaches `cap`.
	 * `inlined` holds the structures already being summed field by field, so a structure that holds itself is walked.
	 */
	private function sumInto(owner: String, child: ShapeNode, value: Expr, acc: String, exit: Bool, inlined: Array<String>): Array<Expr> {
		final optional: Bool = child.annotations[AnnotationKeys.BASE_OPTIONAL] == true;
		return switch child.kind {
			case Ref:
				final ref: String = child.annotations[AnnotationKeys.BASE_REF];
				if (!_weighing.has(ref)) return [];
				final local: String = fresh('_v');
				final target: ShapeNode = ruleNode(ref);
				final body: Array<Expr> = [];
				if (target.kind == Seq && !inlined.contains(ref)) {
					for (f in target.children)
						for (s in sumInto(
							ref, f, field(ident(local), f.annotations[AnnotationKeys.BASE_FIELD_NAME]), acc, exit, inlined.concat([ref])
						)) body.push(s);
				} else {
					body.push(macro $i{acc} += ${walkCall(ref, ident(local))});
					if (exit) body.push(macro if ($i{acc} >= $i{CAP}) return $i{acc});
				}
				if (body.length == 0) return [];
				[finalVar(local, value), optional ? macro if ($i{local} != null) $b{body} : macro $b{body}];
			case Star:
				final item: String = fresh('_e');
				final inner: Array<Expr> = sumInto(
					owner, child.children[0],
					starWrapped(owner, child) ? field(ident(item), PairedShapeLowering.ENVELOPE_FIELD) : ident(item), acc, exit, inlined
				);
				if (inner.length == 0) return [];
				final list: String = fresh('_l');
				final loop: Expr = macro for ($i{item} in $i{list}) $b{inner};
				[finalVar(list, value), optional ? macro if ($i{list} != null) $loop : loop];
			case _: [];
		};
	}

	/** The call of the walk of `rule` over `value`, passing the cap and the walk's mode on. */
	private function walkCall(rule: String, value: Expr): Expr {
		return { expr: ECall(ident(walkName(rule)), [value, ident(CAP), ident(SUM_MODE)]), pos: Context.currentPos() };
	}

	/**
	 * The case body of a `@:weightSum` constructor: its sum in a walk serving a scope that sums its rule, else `stmts`;
	 * `null` without a sum tag or with no root summing its rule. It names the arguments it reads in `binds`.
	 */
	private function summedBody(rule: String, branch: ShapeNode, binds: Map<Int, String>, stmts: Array<Expr>): Null<Expr> {
		final sumInts: Null<Array<Int>> = weightInts(branch, SUM_META);
		final modes: Array<Int> = _sumModes[rule] ?? [];
		if (sumInts == null || modes.length == 0) return null;
		final sum: Array<Expr> = sumWeight(rule, branch, sumInts, binds);
		final summing: Expr = modes.fold((m, acc) -> macro $acc || $i{SUM_MODE} == $v{m}, macro false);
		return macro if ($summing)
			$b{sum}
		else
			$b{stmts};
	}

	/** Whether `tag` is a weight tag: one that shapes no token, so a pass reading a node's metadata for its syntax passes over it. */
	public static inline function isWeightTag(tag: String): Bool {
		return tag == WEIGHT_META || tag == AT_ROOT_META || tag == THROUGH_META || tag == TAIL_META || tag == SUM_META;
	}

	private static function upToName(name: String): String {
		return '${name}UpTo';
	}

	private static function walkName(rule: String): String {
		return '_layoutWeight${simpleName(rule)}';
	}

	private static function tailName(rule: String): String {
		return '_layoutTail${simpleName(rule)}';
	}

}
#end
