package anyparse.check.haxe.facts;

import anyparse.check.Check.OracleType;
import anyparse.check.Check.TypeOracle;
import anyparse.check.FactsOracle.AppendedValue;
import anyparse.check.FactsOracle.CompiledArgument;
import anyparse.check.FactsOracle.CompiledConstructor;
import anyparse.check.FactsOracle.CompiledDeclaration;
import anyparse.check.FactsOracle.EnumValueReads;
import anyparse.check.FactsOracle.InheritedMember;
import anyparse.check.haxe.facts.FactsTypeSpelling.TypeScope;
import anyparse.check.scan.CaseValueKey;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CompilerFacts;
import anyparse.query.EditJournal;
import anyparse.query.FactKinds;
import anyparse.query.FactsAppends;
import anyparse.query.FactsTypeText;
import anyparse.query.FactsTypeTree;
import anyparse.query.LexicalRegions;
import anyparse.query.SourceText;
import anyparse.query.SymbolIndexHost;

using anyparse.util.Groups;
using StringTools;

/** Why the facts oracle names no type (`OracleType.Declined`): the reasons it gives of its own, besides a disagreement it spells out. */
enum abstract FactsDecline(String) to String {
	var FileNotCompiled = 'no oracle configuration compiles this file';
	var CodeNotCompiled = 'no oracle configuration compiles this code — a conditional branch every build leaves out';
	var Rewritten = 'the run rewrote this file after the compiler typed it, so no fact names its text';
	var Unbound = 'the compiler left its type unknown (an unbound monomorph)';
	var NoFact = 'the compiler recorded no type for it';
	var Unspellable = "its type is an abstract's statics or implementation class, which no source can spell";
	var ParamMismatch = "the compiler's parameter list does not match the declaration's";
	var DynamicSource = 'a `Dynamic` value flows into it, so the type the compiler gave it was inferred from its uses, not from the value';
	var Shifted = 'it sits in a string after an escape sequence, where the compiler shifts the ranges of the interpolated code';
	var Elsewhere = 'the facts place this code in another member or type than the file as it is now does';
}

/** Where one file's facts are read: the table, the file and its key there, the map from its text now to the one they describe. */
private typedef FactsSite = {

	final facts: CompilerFacts;
	final file: String;
	final key: String;

	/** The text `facts` describe. */
	final text: String;

	/** The file's text now. */
	final current: String;

	/** The types `typesIn` read, once it has. */
	var types: Null<Array<{ id: String, span: Span }>>;

	/** The lexical regions of `text`, once `escapedBefore` read them. */
	var regions: Null<Array<LexRegion>>;

}

/** The member and the type holding a span of a file as it is now, and the member's own span; null where it lies in none. */
private typedef Home = { final member: Null<String>; final type: Null<String>; final span: Null<Span>; }

/**
 * A `TypeOracle` over the compiler's typed facts (`CompilerFacts`): the type every oracle configuration gave a
 * declaration when it typed the code, read off the table the run already compiled — a local's `VarFact`, a function
 * node's parameters and signature, a type's declared field, the typed sites at an expression.
 *
 * It answers only a type every configuration that compiled the declaration AGREES on: two configurations naming two
 * types (`Null<X>` in one, `X` in another) decline, because one annotation would be wrong in the other build. It also
 * declines a type no source can write: an unknown (an unbound monomorph, or nesting past the facts' depth bound), a type
 * parameter of a declaration the site is not inside, and an abstract's statics or implementation class — and a local or
 * a return a `Dynamic` value flows into, whose type the compiler inferred from its uses. The type is then spelled as Haxe
 * source (`FactsTypeSpelling`), still fully qualified, for the check's own normaliser.
 *
 * Code no configuration compiled has no facts and declines. A file the run REWROTE after the compile is read at the text
 * the compile read, and a declaration is placed there only through the edits the run recorded applying (`EditJournal`)
 * and only when the whole member holding it is text no edit touched: what the compiler inferred rests on all of it, so a
 * member an edit rewrote, reordered or moved declines, and so does every declaration of a file whose history was not
 * recorded. Only a file whose compiled text is gone altogether goes to `fallback`, an oracle reading the tree as it is now.
 *
 * Independently of how a declaration was placed, the member and the type holding it in the facts must be the ones
 * holding it in the file as it is now (`FactsDecline.Elsewhere`).
 */
@:nullSafety(Strict) final class FactsTypeOracle implements FactsOracle {

	/** The nullable wrapper's own name: never the type of a value `typeIdAt` names. */
	private static inline final NULL_TYPE: String = 'Null';

	/** The suffix of an abstract's implementation class: its members are the abstract's. */
	private static inline final IMPL_SUFFIX: String = '_Impl_';

	/** A supertype's metadata whose macro runs over every subtype as its own `@:build` (`inheritedMember`). */
	private static inline final AUTO_BUILD_META: String = ':autoBuild';

	/** The scope of a type that takes no type parameter. */
	private static final NO_PARAMETERS: TypeScope = { owner: null, method: null };

	/** The table this oracle reads. */
	public final facts: CompilerFacts;

	/** Table key -> where the facts of that file are read, settled on first need. */
	private final _sites: Map<String, Null<FactsSite>> = [];

	private final _current: (String) -> Null<String>;
	private final _journal: Null<EditJournal>;
	private final _plugin: GrammarPlugin;
	private final _fallback: Null<() -> Null<TypeOracle>>;

	/** `facts` read as the compile read each file (`CompilerFacts.asCompiled`), built on first need. */
	private var _asCompiled: Null<CompilerFacts> = null;

	/**
	 * The oracle over `facts`, reading a file's text as it is now through `current` and parsing it with `plugin`. `journal`
	 * holds the edits the run applied since the compile, null when it recorded none. `fallback` answers for a file whose
	 * compiled text is gone.
	 */
	public function new(
		facts: CompilerFacts, current: (String) -> Null<String>, journal: Null<EditJournal>, plugin: GrammarPlugin,
		?fallback: () -> Null<TypeOracle>
	) {
		this.facts = facts;
		_current = current;
		_journal = journal;
		_plugin = plugin;
		_fallback = fallback;
	}

	/**
	 * The id of the type every configuration gave the expression at `expr` (`valueType`) — a `Null<…>` unwrapped when
	 * `unwrapNull` (`FactsTypeText.unwrapNull`), type arguments dropped — when it names a type the facts hold; null
	 * otherwise: a declined answer, a type parameter, a function or structure type, or a `Null<…>` kept.
	 */
	public function typeIdAt(file: String, expr: Span, unwrapNull: Bool): Null<String> {
		final spelled: String = switch valueType(file, expr) {
			case Typed(type): type;
			case Declined(_): return null;
		};
		final id: String = CompilerFacts.baseId(unwrapNull ? FactsTypeText.unwrapNull(spelled) : spelled);
		return id == NULL_TYPE || facts.type(id) == null ? null : id;
	}

	public function localType(file: String, decl: Span, name: String, nameEnd: Int): OracleType {
		return resolve(file, decl, nameOf(name, nameEnd), o -> o.localType(file, decl, name, nameEnd), (site, at, here) -> {
			final nodes: Array<FactNode> = site.facts.nodesAround(site.file, at);
			if (nodes.length == 0) return Declined(FactsDecline.CodeNotCompiled);
			if (!sameHome(site, nodes[nodes.length - 1], here)) return Declined(FactsDecline.Elsewhere);
			final types: Array<String> = [];
			for (n in nodes)
				for (v in n.vars)
					if (v.name == name && v.at.file == site.key && within(at, v.at.span) && !types.contains(v.type)) types.push(v.type);
			// a `Dynamic` initializer binds nothing: the type was inferred from the local's uses, not from its value
			for (n in nodes)
				for (f in n.flows)
					if (f.via == 'var' && f.at.file == site.key && within(at, f.at.span) && dynamicSource(f.from))
						return Declined(FactsDecline.DynamicSource);
			return agreed(types, scopeOf(nodes[nodes.length - 1]), FactsDecline.CodeNotCompiled);
		});
	}

	public function returnType(file: String, fn: Span, name: String, nameEnd: Int): OracleType {
		return resolve(file, fn, nameOf(name, nameEnd), o -> o.returnType(file, fn, name, nameEnd), (site, at, here) -> {
			final nodes: Array<FactNode> = memberFunctions(site, at, name);
			if (nodes.length == 0) return Declined(FactsDecline.CodeNotCompiled);
			if (!nodes.foreach(n -> sameHome(site, n, here))) return Declined(FactsDecline.Elsewhere);
			final types: Array<String> = [];
			for (n in nodes) for (f in n.flows) if (f.via == 'ret' && dynamicSource(f.from)) return Declined(FactsDecline.DynamicSource);
			for (n in nodes) for (v in n.variants) {
				final result: Null<String> = switch FactsTypeTree.read(v.signature) {
					case Function(_, type): FactsTypeTree.text(type);
					case _: null;
				};
				if (result == null) return Declined(FactsDecline.NoFact);
				types.pushUnique(result);
			}
			return agreed(types, scopeOf(nodes[0]), FactsDecline.NoFact);
		});
	}

	public function paramType(file: String, fn: Span, name: String, index: Int, param: String, nameEnd: Int): OracleType {
		return resolve(file, fn, nameOf(param, nameEnd), o -> o.paramType(file, fn, name, index, param, nameEnd), (site, at, here) -> {
			final nodes: Array<FactNode> = memberFunctions(site, at, name);
			if (nodes.length == 0) return Declined(FactsDecline.CodeNotCompiled);
			if (!nodes.foreach(n -> sameHome(site, n, here))) return Declined(FactsDecline.Elsewhere);
			final types: Array<String> = [];
			for (n in nodes) for (v in n.variants) {
				if (index >= v.params.length || v.params[index].name != param) return Declined(FactsDecline.ParamMismatch);
				if (!types.contains(v.params[index].type)) types.push(v.params[index].type);
			}
			return agreed(types, scopeOf(nodes[0]), FactsDecline.NoFact);
		});
	}

	public function fieldType(file: String, field: Span, name: String, nameEnd: Int): OracleType {
		return resolve(file, field, nameOf(name, nameEnd), o -> o.fieldType(file, field, name, nameEnd), (site, at, here) -> {
			var owner: Null<{ id: String, span: Span }> = null;
			for (t in typesIn(site)) if (within(at, t.span)) {
				final best: Null<{ id: String, span: Span }> = owner;
				if (best == null || within(t.span, best.span)) owner = t;
			}
			if (owner == null) return Declined(FactsDecline.CodeNotCompiled);
			if (here.member != name || !sameType(site, owner.id, here)) return Declined(FactsDecline.Elsewhere);
			final types: Array<String> = site.facts.type(owner.id)?.fields.find(f -> f.name == name)?.types ?? [];
			return agreed(types, { owner: owner.id, method: null }, FactsDecline.NoFact);
		});
	}

	public function expressionType(file: String, expr: Span): OracleType {
		return readAt(
			file, expr, o -> o.expressionType(file, expr), (site, at) -> site.facts.valueTypesAt(site.file, at),
			agreed.bind(_, _, FactsDecline.NoFact)
		);
	}

	/**
	 * The simple name of the type every configuration gave the expression at `expr` of `source` — or at the parentheses
	 * directly around it, where the compiler records an operand it typed — when that type is a built-in scalar of the
	 * grammar or one no operator overload can be declared on (`PLAIN_KINDS`); null otherwise. A caller judging operators by
	 * SIMPLE name may meet another declaration of it, so an abstract is never named, whatever the name resolves to there.
	 */
	public function nonOverloadingName(file: String, source: String, expr: Null<Span>): Null<String> {
		if (expr == null) return null;
		final paren: Null<Span> = parenthesized(source, expr);
		final id: Null<String> = typeIdAt(file, expr, true) ?? (paren == null ? null : typeIdAt(file, paren, true));
		final declared: Null<TypeFact> = id == null ? null : facts.type(id);
		final shape: RefShape = _plugin.refShape();
		final builtins: Array<String> = [ for (name in shape.literalTypeNames ?? []) name ].concat(shape.nonNullableTypeNames ?? []);
		return id != null
			&& (builtins.contains(id) || (declared != null && declared.alike && FactKinds.NOMINAL_KINDS.contains(declared.kind)))
			? SourceText.lastSegment(id) : null;
	}

	/**
	 * The type the compiler gave the expression at `expr` ITSELF: what `expressionType` answers without the flows. A flow's
	 * source type is the value's before a conversion at that range, which a check-type `(e : T)` records at its own range:
	 * the type of the inner value, not of the expression.
	 */
	public function valueType(file: String, expr: Span): OracleType {
		return readAt(file, expr, o -> o.expressionType(file, expr), (site, at) -> {
			final typed: Null<String> = site.facts.typeOfExpressionAt(site.file, at);
			typed == null ? [] : [typed];
		}, agreed.bind(_, _, FactsDecline.NoFact));
	}

	/**
	 * The type every configuration gave the value of the expression at `expr`, as the facts spell it — unspelled, fully
	 * qualified, a `Null<…>` kept (`CompilerFacts.valueTypesAt`) — placed as `expressionType` places it; null wherever that
	 * declines or the configurations disagree.
	 */
	public function factsTypeAt(file: String, expr: Span): Null<String> {
		final answer: OracleType = readAt(
			file, expr, _ -> Declined(FactsDecline.Rewritten), (site, at) -> site.facts.valueTypesAt(site.file, at),
			(types, _) -> types.length == 1 ? Typed(types[0]) : Declined(FactsDecline.NoFact)
		);
		return switch answer {
			case Typed(type): type;
			case Declined(_): null;
		};
	}

	/**
	 * Whether the text of `file` now is the text the compile read, unrewritten: a range of it then names what the
	 * same range of the facts names, for a reader asking the table by range (`StaticExtensionFacts`).
	 */
	public function readsAsCompiled(file: String): Bool {
		final site: Null<FactsSite> = facts.compiled(file) ? siteOf(file) : null;
		return site != null && site.facts == facts && site.text == site.current;
	}

	/**
	 * Whether every call fact at the range `call` of `file` — at least one — dispatches to one field every configuration
	 * typed alike, neither a macro nor overloaded, declared with a closed result (`FactsTypeTree.isClosed`): the call's type
	 * is then that result whatever its arguments are. Asked by range, so only of the text the compile read (`readsAsCompiled`).
	 */
	public function callResultClosed(file: String, call: Span): Bool {
		function closedResult(target: Null<String>): Bool {
			final dot: Int = target?.lastIndexOf('.') ?? -1;
			if (target == null || dot <= 0) return false;
			final name: String = target.substr(dot + 1);
			final declared: Array<FieldDeclFact> = (facts.type(target.substr(0, dot))?.fields ?? []).filter(f -> f.name == name);
			if (declared.length != 1) return false;
			final field: FieldDeclFact = declared[0];
			if (field.types.length != 1 || field.kinds.contains(FactKinds.MACRO) || field.overloads.exists(n -> n > 0)) return false;
			return switch FactsTypeTree.read(field.type) {
				case Function(_, result): FactsTypeTree.isClosed(result);
				case _: false;
			};
		}
		final calls: Array<CallFact> = readsAsCompiled(file) ? facts.callsAt(file, call) : [];
		return calls.length > 0 && calls.foreach(c -> closedResult(c.target));
	}

	/**
	 * Whether at least one enum the facts hold declares a constructor `callee` taking an argument `index`, and every such
	 * constructor types that argument closed (`FactsTypeTree.isClosed`): the name alone does not say which enum a pattern
	 * is of, though one taking fewer arguments it cannot be.
	 */
	public function constructorArgumentClosed(callee: String, index: Int): Bool {
		var seen: Bool = false;
		for (id in facts.typeIds()) {
			final t: Null<TypeFact> = facts.type(id);
			if (t != null && t.kind == FactKinds.ENUM) for (c in t.constructors) if (c.name == callee) switch FactsTypeTree.read(c.type) {
				// one taking no argument, or fewer, is no constructor a pattern with this argument can be of
				case Named(_, _):
				case Function(args, _) if (index >= args.length):
				case Function(args, _) if (FactsTypeTree.isClosed(args[index].type)):
					seen = true;
				case _:
					return false;
			}
		}
		return seen;
	}

	/**
	 * What the builds typed of the supertypes of the type `owner` that `file` declares, by its simple name, about a member
	 * `name`: `Untyped` when no build typed that type there or one of its supertypes, `Declared` when a supertype declares
	 * a member so named in some build, `AutoBuilt` when one carries `@:autoBuild` — whose macro runs over the type as its
	 * own `@:build` — and `Undeclared` otherwise. The first supertype that answers decides, in the order the facts list them.
	 */
	public function inheritedMember(file: String, owner: String, name: String): InheritedMember {
		final ids: Array<String> = typedIds(file, owner);
		if (ids.length == 0) return Untyped;
		for (id in ids) for (sup in facts.supertypesOf(id)) {
			final declared: Null<TypeFact> = facts.type(sup);
			if (declared == null) return Untyped;
			if (declared.fields.exists(f -> f.name == name)) return Declared(sup);
			if (declared.meta.contains(AUTO_BUILD_META)) return AutoBuilt(sup);
		}
		return Undeclared;
	}

	/** Whether every configuration gave `expr` one type and declared it a class, extern in none. */
	public function compiledClassAt(file: String, expr: Span): Bool {
		final id: Null<String> = typeIdAt(file, expr, false);
		final declared: Null<TypeFact> = id == null ? null : facts.type(id);
		return declared != null && declared.alike && declared.kind == FactKinds.CLASS && !declared.isExtern;
	}

	public function enumValueReads(file: String, owner: String): Null<EnumValueReads> {
		final ids: Array<String> = typedIds(file, owner);
		if (ids.length != 1) return null;
		final id: String = ids[0];
		return { type: id, keys: enumValueKeys(id) };
	}

	public function enumValuesReadAt(file: String, span: Span): Null<Array<String>> {
		if (!facts.compiled(file)) return null;
		final site: Null<FactsSite> = siteOf(file);
		if (site == null || site.text != site.current) return null;
		final nodes: Array<FactNode> = site.facts.nodesAround(site.file, span);
		if (nodes.length == 0) return null;
		final types: Array<String> = [];
		for (n in nodes)
			for (v in n.enumValues)
				if (v.at.file == site.key && v.at.span.to == span.to && v.at.span.from <= span.from && !types.contains(v.type))
					types.push(v.type);
		return types;
	}

	public function compiledDeclaration(id: String): Null<CompiledDeclaration> {
		final t: Null<TypeFact> = facts.type(id);
		if (t == null || !t.alike || t.params.length > 0) return null;
		if (t.kind == FactKinds.TYPEDEF) return t.targets.length != 1
			? null
			: switch FactsTypeSpelling.spell(t.targets[0], NO_PARAMETERS) {
				case Typed(target): Alias(target);
				case Declined(_): null;
			};
		if (t.kind != FactKinds.ENUM) return null;
		final constructors: Array<CompiledConstructor> = [];
		for (c in t.constructors) {
			final args: Array<CompiledArgument> = FactsTypeSpelling.parametersOf(c.type, NO_PARAMETERS) ?? return null;
			// one name two builds declare with different arguments is no one constructor a pattern reads against
			if (constructors.exists(k -> k.name == c.name)) return null;
			constructors.push({ name: c.name, args: args });
		}
		return Enumeration(constructors);
	}

	public function appendedValue(file: String, comprehension: Span, body: Span, value: Span): AppendedValue {
		// the type a name of a plain typedef stands for
		function followed(type: String): String {
			return switch compiledDeclaration(type) {
				case Alias(target): followed(target);
				case _: type;
			};
		}
		function typed(key: Span, read: (FactsSite, Span) -> Array<String>): OracleType {
			return readAt(file, key, _ -> Declined(FactsDecline.Rewritten), read, agreed.bind(_, _, FactsDecline.NoFact));
		}
		final own: OracleType = typed(value, (site, at) -> FactsAppends.valuesAt(site.facts, site.file, at));
		final expected: OracleType = typed(body, (site, at) -> {
			final shift: Int = at.from - body.from;
			final whole: Span = new Span(comprehension.from + shift, comprehension.to + shift);
			FactsAppends.arraysAt(site.facts, site.file, whole, at).map(array -> switch FactsTypeTree.read(array) {
				case Named(_, [element]): FactsTypeTree.text(element);
				case _: array;
			});
		});
		return switch [own, expected] {
			case [Typed(type), Typed(element)]: followed(type) == followed(element) ? AsElement : Unlike(type, element);
			case [Declined(reason), _], [_, Declined(reason)]: Unproven(reason);
		};
	}

	/**
	 * The answer `settle` makes of the types `read` takes from the facts of `file` at `expr`, given the scope of the code
	 * there. Declined when the facts cannot be read there: `file` has none (`resolve`, which asks the fallback through `ask`),
	 * no build typed code there, the compiler shifted its range (`escapedBefore`), or the facts place it in another member or
	 * type.
	 */
	private function readAt(
		file: String, expr: Span, ask: (TypeOracle) -> OracleType, read: (FactsSite, Span) -> Array<String>,
		settle: (Array<String>, TypeScope) -> OracleType
	): OracleType {
		return resolve(file, expr, expr, ask, (site, at, here) -> {
			final nodes: Array<FactNode> = site.facts.nodesAround(site.file, at);
			return if (nodes.length == 0)
				Declined(FactsDecline.CodeNotCompiled)
			else if (escapedBefore(site, at))
				Declined(FactsDecline.Shifted)
			else if (sameHome(site, nodes[nodes.length - 1], here))
				settle(read(site, at), scopeOf(nodes[nodes.length - 1]))
			else
				Declined(FactsDecline.Elsewhere);
		});
	}

	/**
	 * Whether `at` lies inside a string literal of the text `site` describes after an escape sequence of it: the compiler
	 * places the code of an interpolation hole there at a range shifted by the escapes before it, where it can name
	 * another expression exactly.
	 */
	private function escapedBefore(site: FactsSite, at: Span): Bool {
		final regions: Array<LexRegion> = site.regions ?? _plugin.lexicalRegions(site.text);
		site.regions = regions;
		final literal: Null<LexRegion> = LexicalRegions.regionAt(at.from, regions);
		return literal != null && literal.kind == StringLit && site.text.substring(literal.from, at.from).indexOf('\\') >= 0;
	}

	/**
	 * `query` asked of where the facts of `file` are read, with `key` — the declaration's name token, or the expression —
	 * placed in the text they describe, and the member and type holding `span` now; `Declined` when the file has none, or
	 * when `key` lies in text the run rewrote since the compile. A file whose facts cannot be placed at all is asked of the
	 * fallback oracle through `ask`, when there is one.
	 */
	private function resolve(
		file: String, span: Span, key: Span, ask: (TypeOracle) -> OracleType, query: (FactsSite, Span, Home) -> OracleType
	): OracleType {
		if (!facts.compiled(file)) return Declined(FactsDecline.FileNotCompiled);
		final site: Null<FactsSite> = siteOf(file);
		if (site == null) {
			final fallback: Null<() -> Null<TypeOracle>> = _fallback;
			final other: Null<TypeOracle> = fallback == null ? null : fallback();
			return other == null ? Declined(FactsDecline.Rewritten) : ask(other);
		}
		final here: Home = homeOf(site, span);
		if (site.text == site.current) return query(site, key, here);
		final journal: Null<EditJournal> = _journal;
		final member: Null<Span> = here.span;
		if (journal == null) return Declined(EditJournal.UNMAPPED_NO_HISTORY);
		if (member == null) return Declined(FactsDecline.Elsewhere);
		// the WHOLE member is placed, not the declaration alone: what the compiler inferred there rests on all of its text
		return switch journal.back(site.text, site.current, member) {
			case Mapped(at) if (site.text.substring(at.from, at.to) == site.current.substring(member.from, member.to)):
				query(site, new Span(key.from + at.from - member.from, key.to + at.from - member.from), here);
			case Mapped(_): Declined(EditJournal.UNMAPPED_REWRITTEN);
			case Unmapped(reason): Declined(reason);
		};
	}

	/** The member and the type holding `span` in the file of `site` as it is now; null names where it lies in none. */
	private function homeOf(site: FactsSite, span: Span): Home {
		final shape: RefShape = _plugin.refShape();
		final members: Array<String> = shape.memberDeclKinds ?? [];
		final types: Array<String> = shape.typeDeclKinds ?? [];
		var member: Null<String> = null;
		var memberSpan: Null<Span> = null;
		var type: Null<String> = null;
		function walk(node: QueryNode): Void {
			final at: Null<Span> = node.span;
			if (at != null && (at.from > span.from || span.to > at.to)) return;
			if (at != null && members.contains(node.kind)) {
				member = node.name;
				memberSpan = at;
			}
			if (at != null && types.contains(node.kind)) {
				// a modified declaration (`final class`) wraps the named form it modifies
				type = node.name ?? node.children.find(c -> c.name != null)?.name;
				member = null;
				memberSpan = null;
			}
			for (c in node.children) walk(c);
		}
		final tree: Null<QueryNode> = try _plugin.parseFile(site.current) catch (exception: haxe.Exception) null;
		if (tree != null) walk(tree);
		return { member: member, type: type, span: memberSpan };
	}

	/**
	 * Whether the node `n` belongs to the member and the type `here` names: its member by `memberOf`, its owner by its simple
	 * name, an abstract's implementation class as the abstract and a `@:generic` copy as its generic class.
	 */
	private function sameHome(site: FactsSite, n: FactNode, here: Home): Bool {
		final member: Null<String> = here.member;
		return member != null && memberOf(n) == member && sameType(site, n.owner, here);
	}

	/**
	 * Where the facts of `file` are read: the table itself when the text it describes is still at hand — mapped onto the
	 * file as it is now when the run changed it since — else the table as the compile read it (`asCompiled`), which a file
	 * the run rewrote answers at its original text; null when neither holds the text the compile read.
	 */
	private function siteOf(file: String): Null<FactsSite> {
		final key: String = facts.keyOf(file);
		if (_sites.exists(key)) return _sites[key];
		final current: Null<String> = _current(file);
		var table: CompilerFacts = facts;
		var text: Null<String> = facts.sourceOf(key);
		if (text == null) {
			final compiled: CompilerFacts = _asCompiled ?? facts.asCompiled();
			_asCompiled = compiled;
			table = compiled;
			text = compiled.sourceOf(key);
		}
		final site: Null<FactsSite> = text == null || current == null ? null : {
			facts: table,
			file: file,
			key: key,
			text: text,
			current: current,
			types: null,
			regions: null
		};
		_sites[key] = site;
		return site;
	}

	/**
	 * The typed bodies of the member function `name` of the type holding `at` (its name token, or one of its parameters'):
	 * nested functions, inlined copies and macro-placed bodies are not the member's own.
	 */
	private function memberFunctions(site: FactsSite, at: Span, name: String): Array<FactNode> {
		final owners: Array<String> = [ for (t in typesIn(site)) if (within(at, t.span)) t.id ];
		return [
			for (n in site.facts.nodesIn(site.file))
				if (
					FactKinds.OWN_BODY_KINDS.contains(n.kind)
					&& !n.generated && n.inlinedFrom == null
					&& owners.contains(n.owner)
					&& memberOf(n) == name
				)
					n
		];
	}

	/** The keys of the values of the enum abstract `type` (its id) the code of every node of the table reads. */
	private function enumValueKeys(type: String): Array<String> {
		final out: Array<String> = [];
		for (id in facts.nodeIds()) {
			final n: Null<FactNode> = facts.node(id);
			if (n != null) for (v in n.enumValues) if (v.type == type) {
				// a value's own declaration is a field of the abstract's implementation initialized with the constant: no read
				if (n.kind == FactKinds.VAR && SourceText.lastSegment(n.owner) == SourceText.lastSegment(v.type) + IMPL_SUFFIX) continue;
				final value: Null<String> = CaseValueKey.ofConstant(v.kind, v.text);
				if (value != null && !out.contains(value)) out.push(value);
			}
		}
		return out;
	}

	/** The ids of the types the builds typed named `owner` and declared in `file`. */
	private function typedIds(file: String, owner: String): Array<String> {
		final key: String = facts.keyOf(file);
		return [ for (id in facts.typeIds()) if (SourceText.lastSegment(id) == owner && facts.typePosition(id)?.file == key) id ];
	}

	/**
	 * The oracle a check or a fix of `file`, whose text is `source` now, asks over the run's facts (`runFacts`) — the door a
	 * structural rule reads the compiler's facts through — placing a rewritten file through the run's edit journal; null
	 * when the run has no such facts. It has no fallback: a file whose compiled text is gone declines.
	 */
	public static function forFix(plugin: GrammarPlugin, file: String, source: String): Null<FactsTypeOracle> {
		final facts: Null<CompilerFacts> = runFacts(plugin);
		return facts == null ? null : new FactsTypeOracle(facts, f -> f == file ? source : null, journalOf(plugin), plugin);
	}

	/**
	 * `forFix` for a question a CHECK asks while a `--fix` run is under way — the run that reads compiler facts, marked by
	 * its edit journal (`CachingGrammarPlugin.editJournal`), whose fix gates compile them anyway — and null in any other
	 * run: a report run never pays for a facts compile on a check's behalf. The operator-overload gate asks here
	 * (`OperatorSelection`), in the run phase as in the fix phase, so a site only the facts prove is reported by the run
	 * that will fix it.
	 */
	public static function forFixRun(plugin: GrammarPlugin, file: String, source: String): Null<FactsTypeOracle> {
		return journalOf(plugin) == null ? null : forFix(plugin, file, source);
	}

	/** The run's facts as the oracle over `files`, each read as it is now; `fallback` answers for a file whose compiled text is gone. */
	public static function forFiles(
		plugin: GrammarPlugin, files: Array<{ file: String, source: String }>, fallback: () -> Null<TypeOracle>
	): Null<FactsTypeOracle> {
		final facts: Null<CompilerFacts> = runFacts(plugin);
		if (facts == null) return null;
		final current: Map<String, String> = [ for (entry in files) entry.file => entry.source ];
		return new FactsTypeOracle(facts, file -> current[file], journalOf(plugin), plugin, fallback);
	}

	/** The token of `name` ending at `nameEnd`. */
	private static inline function nameOf(name: String, nameEnd: Int): Span {
		return new Span(nameEnd - name.length, nameEnd);
	}

	/** Whether `inner` lies within `outer`. */
	private static inline function within(inner: Span, outer: Span): Bool {
		return outer.from <= inner.from && inner.to <= outer.to;
	}

	/**
	 * The compiler facts of the run `plugin` serves (`SymbolIndexHost.compilerFacts`), when every configuration contributed
	 * to them: a configuration missing from the table could type a declaration differently, and agreement is what a facts
	 * answer rests on. Null otherwise, or when the run reads none.
	 */
	private static function runFacts(plugin: GrammarPlugin): Null<CompilerFacts> {
		final facts: Null<CompilerFacts> = plugin is SymbolIndexHost ? (cast plugin: SymbolIndexHost).compilerFacts() : null;
		return facts == null || !facts.complete() ? null : facts;
	}

	/** The span of the parentheses directly around `at` in `source`, or null. */
	private static function parenthesized(source: String, at: Span): Null<Span> {
		var from: Int = at.from - 1;
		while (from >= 0 && source.isSpace(from)) from--;
		var to: Int = at.to;
		while (to < source.length && source.isSpace(to)) to++;
		return from >= 0 && to < source.length && source.fastCodeAt(from) == '('.code && source.fastCodeAt(to) == ')'.code
			? new Span(from, to + 1) : null;
	}

	/** Whether the typed type `owner` is the type `here` names (see `sameHome`). */
	private static function sameType(site: FactsSite, owner: String, here: Home): Bool {
		final generic: Null<String> = site.facts.type(owner)?.genericOf;
		var id: String = generic == null ? owner : CompilerFacts.baseId(generic);
		id = SourceText.lastSegment(id);
		if (id.endsWith(IMPL_SUFFIX)) id = id.substr(0, id.length - IMPL_SUFFIX.length);
		return here.type != null && id == here.type;
	}

	/** Whether a value of the facts type `from` is `Dynamic` or holds it: assigning it binds no monomorph. */
	private static function dynamicSource(from: String): Bool {
		return from == 'Dynamic' || from.startsWith('Dynamic<') || from.startsWith('Null<Dynamic');
	}

	/** The one type all of `types` agree on, spelled; `none` when there is none, a decline naming them when several. */
	private static function agreed(types: Array<String>, scope: TypeScope, none: String): OracleType {
		return if (types.length == 0)
			Declined(none)
		else if (types.length > 1)
			Declined('the oracle configurations type it differently: ${types.join(' / ')}')
		else
			FactsTypeSpelling.spell(types[0], scope);
	}

	/**
	 * The id and range of every type of `file` that owns a typed node there — a type whose members hold no code the
	 * compiler typed has no facts to agree on anyway. Read off the file's nodes rather than the type table, whose every
	 * position would read its own file.
	 */
	private static function typesIn(site: FactsSite): Array<{ id: String, span: Span }> {
		final held: Null<Array<{ id: String, span: Span }>> = site.types;
		if (held != null) return held;
		final out: Array<{ id: String, span: Span }> = [];
		for (n in site.facts.nodesIn(site.file)) if (!out.exists(t -> t.id == n.owner)) {
			final pos: Null<FactPos> = site.facts.typePosition(n.owner);
			if (pos != null && pos.file == site.key) out.push({ id: n.owner, span: pos.span });
		}
		site.types = out;
		return out;
	}

	/** The type parameters in scope inside the node `n`: its owner type's and its member's. */
	private static function scopeOf(n: FactNode): TypeScope {
		return { owner: n.owner, method: memberOf(n) };
	}

	/** The member a node belongs to: its id past the owner, before a nested function's offset or an overload's index. */
	private static function memberOf(n: FactNode): Null<String> {
		if (!n.id.startsWith('${n.owner}.')) return null;
		var member: String = n.id.substr(n.owner.length + 1);
		for (mark in [FactKinds.NESTED_ID, FactKinds.OVERLOAD_ID, FactKinds.UNIQUE_ID]) {
			final cut: Int = member.indexOf(mark);
			if (cut >= 0) member = member.substr(0, cut);
		}
		return member;
	}

	/** The edits the run behind `plugin` recorded applying since the compile, null when it records none. */
	private static function journalOf(plugin: GrammarPlugin): Null<EditJournal> {
		return plugin is CachingGrammarPlugin ? (cast plugin: CachingGrammarPlugin).editJournal : null;
	}

}
