package anyparse.check.common.types;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.NoAutofix;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.scan.NumericLiteral;
import anyparse.query.IndexScope;
import anyparse.query.ParseGate;
import anyparse.query.SymbolIndex;
import anyparse.query.TreePath;

/** One value of an enum abstract: its name, the integer it holds, where it is declared, whether it is spelled as an OR. */
private typedef FlagValue = {
	final name: String;
	final value: Int;
	final declFrom: Int;
	final spelledAsUnion: Bool;
}

/** What folding a value's initializer reads: the type's initializers by name and the grammar's literal and fold kinds. */
private typedef Fold = {
	final source: String;
	final identKind: String;
	final initializers: Map<String, QueryNode>;
	final operators: Map<String, String>;
	final literals: Array<String>;
	final depthLimit: Int;
}

/** A named union: the value that is the OR of two or more single-bit values of its type, and those values. */
private typedef NamedUnion = { final union: FlagValue; final flags: Array<FlagValue>; }

/**
 * Flags an `Int` enum abstract that is a set of flags spelled by hand: every value is a single bit or the OR of single
 * bits the type also names, and one of them is such a named union. The flags are a parameterless enum held in the
 * project's bit set (the `bits` option, else `haxe.EnumFlags`): a union is then a set of two members, not a value of its
 * own, and a membership test is `has` instead of `==` against each value holding the bit.
 *
 * A union spelled as an OR is a flag set by its declaration. A union written as a number is not: `0, 1, 2, 3` is as often
 * an ordinal list, so it is reported only when the type's own members test membership by `==` — for each flag of the
 * union, one `||` chain compares one subject with that flag and with the union. Report-only and off by default. A type
 * declared under `#if` (macro-only code among them) is not asked: the index reads no underlying type for it.
 */
@:nullSafety(Strict)
final class HandRolledFlagSet extends RuleBase implements ConfigAware implements NoAutofix implements DefaultOff implements OptionKeyed {

	private static inline final RULE_ID: String = 'hand-rolled-flag-set';

	/** The `apq.json` option naming the project's bit-set type. */
	private static final BITS_OPTION: String = 'bits';

	/** The bit set advised where a project names none. */
	private static final STANDARD_BITS: String = 'haxe.EnumFlags';

	/** The meaning `ExecutionShape.integerFoldOperators` gives the bitwise OR. */
	private static final OR_FOLD: String = 'or';

	/** The linter's per-file config resolver (the `bits` option), or null to read each file's chain from disk. */
	private var _resolveConfig: Null<(String) -> LintConfig> = null;

	public function new() {
		super(
			RULE_ID, 'an Int enum abstract naming the OR of its own single-bit values — a set of flags spelled by hand', RuleCategory.Types
		);
	}

	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_resolveConfig = resolve;
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final shape: RefShape = plugin.refShape();
		final integer: Null<String> = shape.coreValueTypes?.integer;
		if (integer == null) return [];
		final index: SymbolIndex = IndexScope.report(files, plugin);
		final out: Array<Violation> = [];
		for (entry in files) {
			final info: Null<FileInfo> = index.fileInfo(entry.file);
			if (info == null) continue;
			final candidates: Array<TypeDeclInfo> = info.types.filter(type -> type.isEnumAbstract && type.underlyingRaw == integer);
			if (candidates.length == 0) continue;
			final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, entry.source);
			if (tree == null) continue;

			final bits: String = LintConfig.resolveWith(_resolveConfig, entry.file).stringOption(RULE_ID, BITS_OPTION) ?? STANDARD_BITS;
			for (type in candidates) {
				final union: Null<NamedUnion> = reportedUnion(type, tree, entry.source, shape);
				if (union == null) continue;
				final named: String = union.flags.map(flag -> flag.name).join(' | ');
				out.push({
					file: entry.file,
					span: memberAt(tree, union.union.declFrom, shape.fieldDeclKinds ?? [])?.span ?? type.span,
					rule: RULE_ID,
					severity: Severity.Info,
					message: '`${type.name}` is a set of flags spelled by hand: `${union.union.name}` is `$named`'
					+ ' — name the flags as a parameterless enum and hold them in `$bits`'
				});
			}
		}
		return out;
	}

	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return [];
	}

	public function acceptedOptions(): Array<String> {
		return [BITS_OPTION];
	}

	public function noAutofixReason(): String {
		return 'the flag enum and every site of the set are a redesign of the type';
	}

	private static inline function isSingleBit(value: Int): Bool {
		return value != 0 && (value & (value - 1)) == 0;
	}

	/**
	 * The named union a flag-set type is reported for, or null when the type is not one: a union spelled as an OR is one
	 * by its declaration, a union written as a number only once the type's own membership tests treat it as one.
	 */
	private static function reportedUnion(type: TypeDeclInfo, tree: QueryNode, source: String, shape: RefShape): Null<NamedUnion> {
		final values: Null<Array<FlagValue>> = valuesOf(type, tree, source, shape);
		if (values == null) return null;
		final unions: Array<NamedUnion> = namedUnions(values);
		final spelled: Null<NamedUnion> = unions.find(union -> union.union.spelledAsUnion);
		if (spelled != null || unions.length == 0) return spelled;
		final decl: Null<QueryNode> = memberAt(tree, type.span.from, [type.kind]);
		if (decl == null) return null;
		final tests: Array<Array<String>> = membershipTests(decl, values, shape);
		return unions.find(union ->
			union.flags.filter(flag -> !tests.exists(names -> names.contains(flag.name) && names.contains(union.union.name))).length == 0
		);
	}

	/**
	 * Every value of the type as a non-negative integer, or null when one is anything else: an initializer is a numeric
	 * literal, another value of the type named bare, or a fold of them by `ExecutionShape.integerFoldOperators`'s `or`.
	 */
	private static function valuesOf(type: TypeDeclInfo, tree: QueryNode, source: String, shape: RefShape): Null<Array<FlagValue>> {
		final fieldKinds: Array<String> = shape.fieldDeclKinds ?? [];
		final fields: Array<MemberInfo> = type.members.filter(member -> !member.isStatic && fieldKinds.contains(member.kind));
		final initializers: Map<String, QueryNode> = [];
		for (field in fields) {
			final initializer: Null<QueryNode> = memberAt(
				tree, field.declFrom, fieldKinds
			)?.children.find(child -> child.kind == field.initializerKind);
			if (field.guarded || initializer == null) return null;
			initializers[field.name] = initializer;
		}
		final fold: Fold = {
			source: source,
			identKind: shape.identKind,
			initializers: initializers,
			operators: shape.execution?.integerFoldOperators ?? [],
			literals: shape.numericLiteralKinds ?? [],
			depthLimit: fields.length
		};
		final values: Array<FlagValue> = [];
		for (field in fields) {
			final initializer: Null<QueryNode> = initializers[field.name];
			final folded: Null<Int> = initializer == null ? null : foldedValue(initializer, 0, fold);
			if (initializer == null || folded == null) return null;
			final value: Int = folded;
			values.push({
				name: field.name,
				value: value,
				declFrom: field.declFrom,
				spelledAsUnion: fold.operators[initializer.kind] == OR_FOLD
			});
		}
		return values.length == 0 ? null : values;
	}

	/**
	 * The named unions of a flag set, or none when the values are not one: a value holding a bit no single-bit value
	 * names is a code, not a flag set.
	 */
	private static function namedUnions(values: Array<FlagValue>): Array<NamedUnion> {
		final singles: Array<FlagValue> = [];
		for (value in values) if (isSingleBit(value.value) && !singles.exists(single -> single.value == value.value)) singles.push(value);
		final unions: Array<NamedUnion> = [];
		for (value in values) if (value.value != 0 && !isSingleBit(value.value)) {
			final flags: Array<FlagValue> = singles.filter(single -> (value.value & single.value) != 0);
			var covered: Int = 0;
			for (flag in flags) covered |= flag.value;
			if (covered != value.value) return [];
			unions.push({ union: value, flags: flags });
		}
		return unions;
	}

	/**
	 * The values each `||` chain inside the type compares one subject with by `==`, one list per chain: a chain whose
	 * every operand is such an equality of the same bare name with a bare value of the type.
	 */
	private static function membershipTests(decl: QueryNode, values: Array<FlagValue>, shape: RefShape): Array<Array<String>> {
		final orKind: Null<String> = shape.logicalOrKind;
		final eqKind: Null<String> = shape.eqKind;
		final tests: Array<Array<String>> = [];
		if (orKind == null || eqKind == null) return tests;
		final or: String = orKind;
		final eq: String = eqKind;
		final names: Array<String> = values.map(value -> value.name);
		function visit(node: QueryNode, insideChain: Bool): Void {
			final chain: Bool = node.kind == or;
			if (chain && !insideChain) {
				final compared: Null<Array<String>> = chainValues(disjuncts(node, or), eq, names, shape.identKind);
				if (compared != null) tests.push(compared);
			}
			for (child in node.children) visit(child, chain);
		}
		visit(decl, false);
		return tests;
	}

	/** The operands of a `||` chain, left to right. */
	private static function disjuncts(node: QueryNode, orKind: String): Array<QueryNode> {
		return node.kind != orKind || node.children.length != 2
			? [node]
			: disjuncts(node.children[0], orKind).concat(disjuncts(node.children[1], orKind));
	}

	/** The values a chain's equalities name, or null unless every operand compares the same subject with a value. */
	private static function chainValues(
		operands: Array<QueryNode>, eqKind: String, names: Array<String>, identKind: String
	): Null<Array<String>> {
		var subject: Null<String> = null;
		final compared: Array<String> = [];
		for (operand in operands) {
			if (operand.kind != eqKind || operand.children.length != 2) return null;
			final left: Null<String> = operand.children[0].kind == identKind ? operand.children[0].name : null;
			final right: Null<String> = operand.children[1].kind == identKind ? operand.children[1].name : null;
			if (left == null || right == null) return null;
			final valueOnRight: Bool = names.contains(right) && !names.contains(left);
			final valueOnLeft: Bool = names.contains(left) && !names.contains(right);
			if (!valueOnRight && !valueOnLeft) return null;
			final tested: String = valueOnRight ? left : right;
			if (subject != null && subject != tested) return null;
			subject = tested;
			compared.push(valueOnRight ? right : left);
		}
		return compared;
	}

	/** The node of one of `kinds` whose span starts at `from`. */
	private static function memberAt(tree: QueryNode, from: Int, kinds: Array<String>): Null<QueryNode> {
		return TreePath.firstAround(tree, new Span(from, from), node -> node.span?.from == from && kinds.contains(node.kind));
	}

	/**
	 * The non-negative integer `node` folds to, or null; a value of the
	 * type named bare folds through its initializer, at most once per value.
	 */
	private static function foldedValue(node: QueryNode, depth: Int, fold: Fold): Null<Int> {
		final span: Null<Span> = node.span;
		if (fold.literals.contains(node.kind) && span != null) {
			final number: Null<Float> = NumericLiteral.valueOf(fold.source.substring(span.from, span.to));
			return number == null || number < 0 || number != Math.ffloor(number) ? null : Std.int(number);
		}
		final name: Null<String> = node.kind == fold.identKind ? node.name : null;
		final named: Null<QueryNode> = name == null ? null : fold.initializers[name];
		if (named != null) return depth < fold.depthLimit ? foldedValue(named, depth + 1, fold) : null;
		if (fold.operators[node.kind] != OR_FOLD || node.children.length != 2) return null;
		final left: Null<Int> = foldedValue(node.children[0], depth, fold);
		final right: Null<Int> = foldedValue(node.children[1], depth, fold);
		return left == null || right == null ? null : left | right;
	}

}
