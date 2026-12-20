package anyparse.check.common.design;

import anyparse.check.scan.CaseValueKey;
import anyparse.query.CtorFieldFold;
import anyparse.query.ParseGate;
import anyparse.query.StdResolver;
import anyparse.query.StringFold.StringFoldSupport;
import anyparse.query.StringFold.StringLiteral;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeNameBinding;
import anyparse.query.TypeSyntax;
import anyparse.query.TypingService.BareBinding;
import anyparse.util.Compare;

using anyparse.util.Arrays;

/** A member of an owner type a fix may name: the qualified path of the type and the member's name. */
typedef OwnerMember = { final path: String; final name: String; }

/**
 * A set constant of an owner type: the member, the strings its array literal holds in order, the standard type its
 * elements are written with, and the predicates testing membership in it.
 */
typedef OwnerSet = {
	final member: OwnerMember;
	final values: Array<String>;
	final element: String;
	final predicates: Array<String>;
}

/**
 * The one answer to "which constants, sets and membership predicates of the configured vocabulary owners hold a kind or a set
 * of kinds". A member counts only where another type reads, in every build, the value it was declared with: a static member
 * of a visibility other than the grammar's default, declared outside any conditional region of a type that is itself
 * declared outside one, and for a value a member outside the grammar's mutable field kinds. A constant holds its literal
 * with no conversion: written with no type or with one binding, where it is declared, the literal's standard type. A set
 * is such a field written as the grammar's read-only array of a standard type, so nothing can change it, whose initializer
 * is an array literal of strings of that type; a predicate is such a function of one parameter, taking the element type
 * and returning the standard boolean type unconverted, whose body only returns the grammar's array membership method of
 * one set, named by no parameter, applied to that parameter.
 */
@:nullSafety(Strict) final class KindOwners {

	private final _constants: Map<String, Array<OwnerMember>> = [];
	private final _sets: Array<OwnerSet> = [];

	/** Read the members of each owner of `owners` that resolves to exactly one type of `index`; any other path adds nothing. */
	public function new(owners: Array<String>, index: SymbolIndex, plugin: GrammarPlugin, caseSeams: CaseValueSeams) {
		for (path in owners) {
			final types: Array<ResolvedType> = index.refs.resolveQualifiedRefAll(path);
			if (types.length == 1 && !types[0].type.guarded) readOwner(path, types[0], index, plugin, caseSeams);
		}
	}

	/** The single-value constants whose value has the `CaseValueKey` `key`. */
	public function constantsHolding(key: String): Array<OwnerMember> {
		return _constants[key] ?? [];
	}

	/** The sets holding exactly `values`: in the same order when `ordered`, else the same distinct strings in any order. */
	public function setsHolding(values: Array<String>, ordered: Bool): Array<OwnerSet> {
		final wanted: String = setKey(values, ordered);
		return _sets.filter(set -> setKey(set.values, ordered) == wanted);
	}

	private function readOwner(
		path: String, resolved: ResolvedType, index: SymbolIndex, plugin: GrammarPlugin, caseSeams: CaseValueSeams
	): Void {
		final shape: RefShape = plugin.refShape();

		final mutable: Array<String> = shape.mutableFieldDeclKinds ?? [];
		final type: TypeDeclInfo = resolved.type;
		final readable: Array<MemberInfo> = type.members.filter(m -> readableFromOutside(m, shape));
		final values: Array<MemberInfo> = readable.filter(m -> !mutable.contains(m.kind));
		for (m in values) {
			final key: Null<String> = typedAsItsLiteral(m, resolved.file, index, plugin) ? CaseValueKey.ofMember(type, m, caseSeams) : null;
			if (key != null) _constants[key] = constantsHolding(key).concat([{ path: path, name: m.name }]);
		}
		final fold: Null<StringFoldSupport> = plugin.stringFoldSupport();
		final source: Null<String> = index.sourceOf(resolved.file.file);
		final tree: Null<QueryNode> = source == null ? null : ParseGate.parseOrNull(plugin, source);
		if (fold == null || source == null || tree == null) return;
		final declarations: Map<Int, QueryNode> = [];
		collectDeclarations(tree, readable, declarations);
		final sets: Array<OwnerSet> = [ for (m in values) {
			final decl: Null<QueryNode> = declarations[m.declFrom];
			final element: Null<String> = readOnlyElementType(m, resolved.file, index, plugin);
			final strings: Null<Array<String>> = decl == null || element == null
				? null : stringsOf(CtorFieldFold.declInitializer(decl, shape), element, shape, fold, source);
			if (strings != null && element != null) {
				final held: Array<String> = strings;
				final elementType: String = element;
				{
					member: { path: path, name: m.name },
					values: held,
					element: elementType,
					predicates: []
				};
			}
		} ];
		for (m in readable) {
			final decl: Null<QueryNode> = declarations[m.declFrom];
			final tested: Null<String> = decl == null ? null : membershipSetOf(decl, shape);
			for (set in sets) if (set.member.name == tested && convertsNothing(m, set.element, resolved.file, index, plugin))
				set.predicates.push(m.name);
		}
		for (set in sets) _sets.push(set);
	}

	/**
	 * Whether another type reads `m` as declared in every build: static, visible, outside conditional regions. A property is
	 * a mutable field in the grammars that have one, so the mutable-kind test of a value also leaves every getter out.
	 */
	private static function readableFromOutside(m: MemberInfo, shape: RefShape): Bool {
		return m.isStatic && m.visibility != null && m.visibility != shape.defaultVisibilityModifierText && !m.guarded;
	}

	/** File each node of `tree` that starts a declaration of `members`, of the member's own kind, by its start. */
	private static function collectDeclarations(node: QueryNode, members: Array<MemberInfo>, out: Map<Int, QueryNode>): Void {
		final from: Null<Int> = node.span?.from;
		if (from != null && members.exists(m -> m.declFrom == from && m.kind == node.kind)) out[from] = node;
		for (c in node.children) collectDeclarations(c, members, out);
	}

	/** The strings of `init` when it is an array literal whose every element is a string literal of the type `element`. */
	private static function stringsOf(
		init: Null<QueryNode>, element: String, shape: RefShape, fold: StringFoldSupport, source: String
	): Null<Array<String>> {
		if (init == null || init.kind != shape.arrayLiteralKind) return null;
		final out: Array<String> = [];
		for (item in init.children) {
			final literal: Null<StringLiteral> = fold.literalOf(item, source);
			final value: Null<String> = literal == null ? null : fold.valueOf(literal);
			if (value == null || shape.literalTypeNames?.get(item.kind) != element) return null;
			out.push(value);
		}
		return out;
	}

	/** The name of the set a one-parameter function returns the membership of its parameter in, or null for any other body. */
	private static function membershipSetOf(fn: QueryNode, shape: RefShape): Null<String> {
		final params: Array<QueryNode> = fn.children.filter(c -> (shape.paramKinds ?? []).contains(c.kind));
		final body: Null<QueryNode> = fn.children.find(c -> (shape.functionBodyKinds ?? []).contains(c.kind));
		final returned: Null<QueryNode> = body == null ? null : returnedOf(body, shape);
		if (params.length != 1 || returned == null) return null;
		final call: QueryNode = returned;
		if (call.kind != shape.callKind || call.children.length != 2) return null;
		final callee: QueryNode = call.children[0];
		final set: Null<QueryNode> = callee.kind == shape.fieldAccessKind && callee.name == shape.execution?.arrayMembershipMethod
			? callee.children[0] : null;
		final arg: QueryNode = call.children[1];
		final param: Null<String> = params[0].name;
		return set != null && set.kind == shape.identKind && set.name != param && arg.kind == shape.identKind && arg.name == param
			? set.name : null;
	}

	/** The value a function body returns: a value return that is an expression body, or the only statement of a block body. */
	private static function returnedOf(body: QueryNode, shape: RefShape): Null<QueryNode> {
		final whole: Bool = (shape.expressionBodyKinds ?? []).contains(body.kind)
			|| (body.kind == shape.blockBodyKind && body.children.length == 1);
		final statement: Null<QueryNode> = whole ? body.children[0] : null;
		return statement != null && (shape.valueReturnKinds ?? []).contains(statement.kind) ? statement.children[0] : null;
	}

	/** One key for a list of strings: the list as written when `ordered`, else its distinct strings sorted. */
	private static function setKey(values: Array<String>, ordered: Bool): String {
		if (ordered) return values.join('\n');
		final distinct: Array<String> = values.distinct();
		distinct.sort(Compare.compareString);
		return distinct.join('\n');
	}

	/**
	 * Whether `m`, declared in `file`, holds its initializer literal as the literal's own type: written with no type, or with
	 * one that is the literal's standard type on every build of that file — so no conversion runs between the literal and the
	 * value another type reads.
	 */
	private static function typedAsItsLiteral(m: MemberInfo, file: FileInfo, index: SymbolIndex, plugin: GrammarPlugin): Bool {
		final kind: Null<String> = m.initializerKind;
		final literal: Null<String> = kind == null ? null : plugin.refShape().literalTypeNames?.get(kind);
		final written: Null<String> = m.typeSource;
		return literal != null && (written == null || isStandard(written, literal, file, m.declFrom, index));
	}

	/**
	 * The element type of `m` when its written type is, on every build of its file, the grammar's read-only array of one
	 * standard type: no code can then change what the set holds, so a reference to it answers as its literal did. Null for
	 * any other type.
	 */
	private static function readOnlyElementType(m: MemberInfo, file: FileInfo, index: SymbolIndex, plugin: GrammarPlugin): Null<String> {
		final readOnly: Null<String> = plugin.refShape().execution?.readOnlyArrayType;
		final written: Null<String> = m.typeSource;
		final syntax: Null<TypeSyntax> = written == null ? null : plugin.typeSyntax(written);
		final head: Null<String> = switch syntax?.shape {
			case Nominal(path, _): path;
			case _: null;
		};
		final args: Array<String> = syntax?.argumentTexts() ?? [];
		final element: Null<String> = args.length == 1 && isStandard(args[0], args[0], file, m.declFrom, index) ? args[0] : null;
		return readOnly != null && head != null && element != null && (head == readOnly || bindsPath(head, readOnly, file, index))
			? element : null;
	}

	/**
	 * Whether the predicate `m` passes the set's element to the membership test and returns its result unconverted: its
	 * parameter written with no type or as the standard element type, its return with none or as the grammar's standard
	 * boolean type, and no type parameter of its own that could rename either.
	 */
	private static function convertsNothing(
		m: MemberInfo, element: String, file: FileInfo, index: SymbolIndex, plugin: GrammarPlugin
	): Bool {
		final boolean: String = plugin.refShape().coreValueTypes?.boolean ?? return false;
		final param: Null<String> = m.paramTypeSources[0];
		final returned: Null<String> = m.returnSource;
		return m.typeParamNames.length == 0
			&& (param == null || isStandard(param, element, file, m.declFrom, index))
			&& (returned == null || isStandard(returned, boolean, file, m.declFrom, index));
	}

	/**
	 * Whether the type name `written`, read at `at` of `file`, is the standard toplevel type `standard` on every build: it is
	 * spelled so, binds only the standard library's declaration of that name (`TypeNameBinding.bindsStdDeclaration`, which
	 * refuses a binding a guarded or unreadable import may change), and no alias of a type outside the index takes the name.
	 */
	private static function isStandard(written: String, standard: String, file: FileInfo, at: Int, index: SymbolIndex): Bool {
		final names: TypeNameBinding = index.refs.names;
		final itself: (ResolvedType) -> Bool = r -> StdResolver.isStdFile(r.file.file) && r.type.name == standard;
		return written == standard
			&& names.bindsStdDeclaration(written, file, at, itself)
			&& switch names.bindingsOf(written, file, at).bound {
				case OutOfIndex(path): path == written;
				case _: true;
			};
	}

	/** Whether the type name `written`, read in `file`, is the type at the path `standard` on every build (`TypingService.bareBinding`). */
	private static function bindsPath(written: String, standard: String, file: FileInfo, index: SymbolIndex): Bool {
		return index.typing.bareBinding(file, written, standard) == BareBinding.Same;
	}

}
