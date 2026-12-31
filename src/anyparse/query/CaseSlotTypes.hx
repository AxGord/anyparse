package anyparse.query;

import anyparse.check.FactsOracle;
import anyparse.query.CasePatterns.PatternIdent;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.MemberLookup.HostedMembers;
import anyparse.query.NominalTypes.ChainTypeContext;
import anyparse.query.ScopeFiles.ParsedFile;
import anyparse.query.SymbolIndex.FileInfo;
import anyparse.query.SymbolIndex.MemberInfo;
import anyparse.query.SymbolIndex.ResolvedType;
import anyparse.query.TypeSyntax.TypeField;
import anyparse.query.TypeSyntax.TypeSyntaxReader;
import anyparse.query.TypingService.Resolution;
import anyparse.runtime.Span;

using anyparse.util.Arrays;
using Lambda;

/** A written type a pattern slot holds. */
typedef SlotType = {

	final source: String;

	/** Where `source` is read; null when the text came from a declaration whose file is not known here. */
	final scope: Null<SlotScope>;

	/** True when `source` mentions type parameters of an enclosing enum, so its own arguments bind nothing here. */
	final argsUnread: Bool;

	/** Whether the slot is an optional parameter, which holds null though `source` writes no wrapper. */
	final optional: SlotOption;

}

/** What a constructor's declaration proves of a parameter being optional (`?p`). */
enum SlotOption {

	/** A call binds it, so it holds null only where its written type does. */
	Required;

	/** It is optional, so the compiler types it behind the nullable wrapper. */
	Optional;

	/** It follows an optional one, which leaves open whether it is optional too. */
	Unproven;

}

/** The file and offset a written type reads from. */
typedef SlotScope = { final file: FileInfo; final at: Int; }

/** A constructor of an enum, declared in a source or compiled, and how many arguments it takes. */
private typedef EnumConstructor = { final name: String; final arity: Int; }

/**
 * What the slots of a `case` pattern hold, read off the declarations of a run's index: the written type a
 * switch subject carries, the type a constructor's parameter takes under the type arguments of the value it
 * matches, whether that type can claim a bare name as a constant, and whether a run of arms matches every
 * constructor of an enum — the one answer to "what type does this slot of a case pattern hold". Every
 * unknown reads as no proof, so a caller acts only on what the declarations state.
 */
@:nullSafety(Strict) final class CaseSlotTypes {

	private final _file: String;
	private final _source: String;
	private final _root: QueryNode;
	private final _shape: RefShape;
	private final _typeSyntax: TypeSyntaxReader;
	private final _constructs: Null<Constructs>;
	private final _provider: TypeInfoProvider;
	private final _index: SymbolIndex;
	private final _facts: Null<FactsOracle>;

	public function new(
		file: String, source: String, root: QueryNode, plugin: GrammarPlugin, provider: TypeInfoProvider, index: SymbolIndex,
		?facts: FactsOracle
	) {
		_file = file;
		_source = source;
		_root = root;
		_shape = plugin.refShape();
		_typeSyntax = plugin.typeSyntax;
		_constructs = plugin.constructs();
		_provider = provider;
		_index = index;
		_facts = facts;
	}

	/**
	 * The type `subject` carries, as its declaration writes it. That declaration may sit in another file, so
	 * the text has no reading scope here and only a name the whole index declares once resolves through it. A type
	 * no declaration of the index states, as a macro defines one, is the type the compiler gave `subject`.
	 */
	public function subjectType(subject: QueryNode): Null<SlotType> {
		final chain: ChainTypeContext = {
			declaredTypeSources: _provider.declaredTypeSources(_source),
			source: _source,
			castTargetSources: TypeInfoMemo.castTargetSources(_provider, _source),
			typeSyntax: _typeSyntax,
			constructs: _constructs
		};
		final node: QueryNode = peeled(subject);
		final written: Null<String> = NominalTypes.expressionTypeSource(
			node, _root, _shape, _provider.declaredTypes(_source), _index, _file, chain
		);
		final source: Null<String> = written == null || undeclared(written) ? compiledTypeOf(node) ?? written : written;
		return source == null ? null : {
			source: source,
			scope: null,
			argsUnread: false,
			optional: Required
		};
	}

	/** The type the slot `target` of `pattern`, a pattern of `switchNode`, holds. */
	public function slotAt(switchNode: QueryNode, pattern: QueryNode, target: QueryNode): Null<SlotType> {
		if (switchNode.children.length == 0) return null;
		final subject: Null<SlotType> = subjectType(switchNode.children[0]);
		return subject == null ? null : typeAt(pattern, subject, target);
	}

	/** The typed proof of a capture in `pattern`, a pattern of `switchNode`, for `CasePatterns.isDecidedCapture`. */
	public function slotProof(switchNode: QueryNode, pattern: QueryNode): (PatternIdent) -> Bool {
		return ident -> {
			final slot: Null<SlotType> = slotAt(switchNode, pattern, ident.node);
			slot != null && rulesOutConstant(slot, ident.name);
		};
	}

	/**
	 * Whether a value of `type` can never compare against the bare `name`. Only the type a pattern expects lends its
	 * own values to a bare name, so a structure, a function, a built-in value type and a declared class pass, and an
	 * enum or enum abstract passes when it declares no such member. A typedef naming a type, a plain abstract and an
	 * unresolved name do not.
	 */
	public function rulesOutConstant(type: SlotType, name: String): Bool {
		final syntax: Null<TypeSyntax> = _typeSyntax(unwrapped(type));
		if (syntax == null) return false;
		return switch syntax.shape {
			case Function(_, _, _), Structure(_): true;
			case Nominal(path, _):
				CasePatterns.isBuiltinValueType(path, _shape)
					|| declarationHolds(declarationOf(path, type.scope), name)
					|| compiledHolds(type, name);
			case _: false;
		};
	}

	/** The path of the nominal type a value of `type` is, its nullable wrapper peeled, or null for any other type. */
	public function nominalOf(type: SlotType): Null<String> {
		final syntax: Null<TypeSyntax> = _typeSyntax(unwrapped(type));
		return switch syntax?.shape {
			case Nominal(path, _): path;
			case _: null;
		};
	}

	/** Whether `name` is a constructor without arguments of the enum a value of `type` is one of. */
	public function arglessConstructor(type: SlotType, name: String): Bool {
		final ctor: Null<EnumConstructor> = constructorsOf(type)?.find(c -> c.name == name);
		return ctor != null && ctor.arity == 0;
	}

	/**
	 * Whether `arms` leave no value of `type` unmatched: `type` is an enum, neither a wrapper nor an optional
	 * parameter admits a null, and each constructor has an unguarded arm matching it whole, its every
	 * argument a wildcard or a proven capture.
	 */
	public function covers(type: SlotType, arms: Array<QueryNode>, scope: PatternNameScope): Bool {
		if (admitsNull(type)) return false;
		final ctors: Array<EnumConstructor> = constructorsOf(type) ?? [];
		if (ctors.length == 0) return false;
		final matched: Array<String> = [];
		for (arm in arms) {
			final run: Array<QueryNode> = CasePatterns.patternRun(arm, _shape);
			if (run.length < arm.children.length && arm.children[run.length].kind == _shape.parenKind) continue;
			final idents: Array<PatternIdent> = CasePatterns.scan(arm, _shape, []).idents;
			for (plain in run) if (plain.children.length == 1) ctorsMatched(plain.children[0], type, ctors, idents, scope, matched);
		}
		return ctors.foreach(m -> matched.contains(m.name));
	}

	/**
	 * Whether a structure pattern `{name: …}` over a value of `type` reads `name` as plain storage, as `value.name` does: the
	 * slot admits no null, and the type is an anonymous structure holding the field or a class whose every declaration of it is
	 * an instance data field with no getter, or a type only the compiler declares aliasing a structure that holds the field as a
	 * required one. An unresolved type reads as no proof.
	 */
	public function readsFieldDirectly(type: SlotType, name: String): Bool {
		if (admitsNull(type)) return false;
		final syntax: Null<TypeSyntax> = _typeSyntax(type.source);
		if (syntax == null) return false;
		return switch syntax.shape {
			case Structure(fields): fields.exists(field -> field.name == name);
			case Nominal(path, _):
				final decl: Null<ResolvedType> = declarationOf(path, type.scope);
				if (decl != null) return decl.type.isAnonStruct || declaresDataField(decl, name);
				final compiled: Null<Array<TypeField>> = compiledStructure(type);
				compiled != null && compiled.exists(field -> field.name == name && !field.optional);
			case _: false;
		};
	}

	/**
	 * Whether the compiler declared a local at `target`, a bare name in `pattern` of `switchNode`, of the type that slot holds: a
	 * capture, whatever value an import the index cannot read may bring under the name.
	 */
	public function compiledCapture(switchNode: QueryNode, pattern: QueryNode, target: QueryNode): Bool {
		final slot: Null<SlotType> = slotAt(switchNode, pattern, target);
		return slot != null && declaredLocal(target, slot);
	}

	/**
	 * Whether `value`, an operand compared with a value of `type`, is a constructor without arguments of the enum that value is
	 * one of, and a `case` pattern spelled the same means it too: `E.X` whose `E` names that enum here, or a bare `X` nothing
	 * outranks. `expected` tells that the compiler types the operand against `type`; without it a bare name another type hosts
	 * a value under may be that value, where the pattern is always the constructor.
	 */
	public function namesConstructor(type: SlotType, value: QueryNode, expected: Bool): Bool {
		final name: String = value.name ?? return false;
		final span: Span = value.span ?? return false;
		final fi: FileInfo = _index.fileInfo(_file) ?? return false;
		final declared: ResolvedType = enumOf(type) ?? return false;
		if (!arglessConstructor(type, name)) return false;
		if (value.kind == _shape.identKind) {
			final entry: ParsedFile = { file: _file, source: _source, tree: _root };
			return (expected || _index.values.hostsOfValue(name).length == 1)
				&& EnumCtorRefs.readsConstructor(entry, name, span, _index, _shape);
		}
		if (value.kind != _shape.fieldAccessKind) return false;
		final qualifier: QueryNode = value.children[0];
		final path: String = qualifier.name ?? return false;
		if (qualifier.kind != _shape.identKind || !TypeResolver.receiverRootIsUnboundType(qualifier, _root, _shape)) return false;
		return switch _index.typing.resolve(fi, path, span.from) {
			case Declared(decl): decl.type == declared.type;
			case Unknown: false;
		};
	}

	/**
	 * Whether `type` says its slot may hold null: written behind the nullable wrapper, or the type of a parameter not
	 * proved a required one.
	 */
	public function admitsNull(type: SlotType): Bool {
		return type.optional != Required || unwrapped(type) != type.source;
	}

	/**
	 * Whether a constructor pattern in a slot of `type` passes over a null, as an `==` with that constructor does: the compiler
	 * tests for null first only behind the nullable wrapper, written or lent by an optional parameter; elsewhere the pattern
	 * reads the null and throws.
	 */
	public function matchesPastNull(type: SlotType): Bool {
		return type.optional == Optional || unwrapped(type) != type.source;
	}

	private inline function wrappers(): Array<String> {
		return _shape.nullableWrapperTypeNames ?? [];
	}

	private inline function unwrapped(type: SlotType): String {
		return NominalTypes.unwrapNullable(type.source, wrappers(), _typeSyntax);
	}

	/** Collects the constructors `pattern` matches whole. */
	private function ctorsMatched(
		pattern: QueryNode, type: SlotType, ctors: Array<EnumConstructor>, idents: Array<PatternIdent>, scope: PatternNameScope,
		out: Array<String>
	): Void {
		final node: QueryNode = peeled(pattern);
		if (node.kind == _shape.orPatternKind) {
			for (side in node.children) ctorsMatched(side, type, ctors, idents, scope, out);
		} else if (node.kind == _shape.identKind) {
			final info: Null<EnumConstructor> = ctors.find(c -> c.name == node.name);
			if (info != null && info.arity == 0) out.push(info.name);
		} else if (node.kind == _shape.callKind && CasePatterns.isNamedCallee(node, _shape)) {
			final info: Null<EnumConstructor> = ctors.find(c -> c.name == node.children[0].name);
			if (info == null || info.arity != node.children.length - 1) return;
			for (i in 1...node.children.length) if (!wholeSlot(node.children[i], slotOf(type, info.name, i - 1), idents, scope)) return;
			out.push(info.name);
		}
	}

	/** Whether the argument `arg` of a pattern takes whatever its slot holds. */
	private function wholeSlot(arg: QueryNode, slot: Null<SlotType>, idents: Array<PatternIdent>, scope: PatternNameScope): Bool {
		final node: QueryNode = peeled(arg);
		if (node.kind == _shape.identKind && node.name == _shape.wildcardPatternName) return true;
		final ident: Null<PatternIdent> = idents.find(i -> i.node == node);
		return ident != null && (
			CasePatterns.isDecidedCapture(
				ident, { typed: false, isDynamic: false }, scope, i -> slot != null && rulesOutConstant(slot, i.name)
			)
			|| (slot != null && declaredLocal(node, slot))
		);
	}

	/** The type `target` meets inside `pattern`, itself matched against `expected`. */
	private function typeAt(pattern: QueryNode, expected: SlotType, target: QueryNode): Null<SlotType> {
		if (pattern == target) return expected;
		if (pattern.kind == _shape.parenKind || pattern.kind == _shape.orPatternKind)
			return pattern.children.findMap(child -> typeAt(child, expected, target));
		if (pattern.kind != _shape.callKind || !CasePatterns.isNamedCallee(pattern, _shape)) return null;
		final ctor: Null<String> = pattern.children[0].name;
		if (ctor == null) return null;
		for (i in 1...pattern.children.length) {
			final slot: Null<SlotType> = slotOf(expected, ctor, i - 1);
			final found: Null<SlotType> = slot == null ? null : typeAt(pattern.children[i], slot, target);
			if (found != null) return found;
		}
		return null;
	}

	/**
	 * What parameter `at` of the constructor `ctor` holds on a value of `expected`. A parameter that is one of the enum's own
	 * type parameters takes the argument the value's type writes, in that type's reading scope; any other reads in the enum's file.
	 * A parameter of an enum only the compiler declares is the type the compiler gave it.
	 */
	private function slotOf(expected: SlotType, ctor: String, at: Int): Null<SlotType> {
		final decl: Null<ResolvedType> = enumOf(expected);
		if (decl == null) return compiledSlotOf(expected, ctor, at);
		final info: Null<MemberInfo> = decl.type.members.find(m -> m.name == ctor);
		if (info == null) return null;
		final written: Null<String> = info.paramTypeSources[at];
		if (written == null) return null;
		final enumSource: Null<String> = _index.sourceOf(decl.file.file);
		// a constructor's own type parameter is whatever the construction instantiates, which no written type here states
		if (
			enumSource == null
			|| CallGraphNames.mentionsTypeName(written, _provider.typeParamNames(enumSource)[info.declFrom] ?? [], _typeSyntax)
		)
			return null;
		// the index keeps where the first optional parameter stands and nothing of those after it
		final optional: SlotOption = if (at < info.paramSkippableFrom)
			Required
		else if (at == info.paramSkippableFrom)
			Optional
		else
			Unproven;
		final names: Array<String> = decl.type.typeParamNames;
		final position: Int = names.indexOf(written);
		if (position < 0) {
			final mentions: Bool = CallGraphNames.mentionsTypeName(written, names, _typeSyntax);
			final wrapsParam: Bool = mentions && names.contains(NominalTypes.unwrapNullable(written, wrappers(), _typeSyntax));
			return wrapsParam ? null : {
				source: written,
				scope: { file: decl.file, at: info.declFrom },
				argsUnread: mentions,
				optional: optional
			};
		}
		if (expected.argsUnread) return null;
		final args: Array<String> = NominalTypes.typeArgumentSourcesOf(unwrapped(expected), _typeSyntax) ?? [];
		final arg: Null<String> = args[position];
		return arg == null ? null : {
			source: arg,
			scope: expected.scope,
			argsUnread: false,
			optional: optional
		};
	}

	/**
	 * The enum a value of `type` is one of: not an enum abstract, which holds values it
	 * does not declare, and not a type naming it through a typedef, which reads as unknown.
	 */
	private function enumOf(type: SlotType): Null<ResolvedType> {
		final syntax: Null<TypeSyntax> = _typeSyntax(unwrapped(type));
		if (syntax == null) return null;
		return switch syntax.shape {
			case Nominal(path, _):
				final decl: Null<ResolvedType> = declarationOf(path, type.scope);
				final aliases: Array<String> = _shape.aliasingDeclKinds ?? [];
				decl != null && (_shape.bareConstructorTypeKinds ?? []).contains(decl.type.kind) && !aliases.contains(decl.type.kind)
					? decl : null;
			case _: null;
		};
	}

	/** The one declaration `path` names: from its reading scope, or across the index when none is known. */
	private function declarationOf(path: String, scope: Null<SlotScope>): Null<ResolvedType> {
		final resolution: Resolution = scope == null
			? _index.typing.resolveUnscoped(path)
			: _index.typing.resolve(scope.file, path, scope.at);
		return switch resolution {
			case Declared(decl): decl;
			case Unknown: null;
		};
	}

	/** Whether a slot of the declared type `decl` lends no constant named `name`. */
	private function declarationHolds(decl: Null<ResolvedType>, name: String): Bool {
		if (decl == null) return false;
		final kind: String = decl.type.kind;
		return if ((_shape.bareConstructorTypeKinds ?? []).contains(kind))
			!decl.type.members.exists(m -> m.name == name)
		else if ((_shape.aliasingDeclKinds ?? []).contains(kind))
			decl.type.isAnonStruct
		else
			(_shape.typeDeclKinds ?? []).contains(kind);
	}

	private function peeled(node: QueryNode): QueryNode {
		var inner: QueryNode = node;
		while (inner.kind == _shape.parenKind && inner.children.length == 1) inner = inner.children[0];
		return inner;
	}

	/** Whether every declaration of `name` in the closure of the class `decl` is an instance data field with no getter. */
	private function declaresDataField(decl: ResolvedType, name: String): Bool {
		if (!(_shape.classDeclKinds ?? []).contains(decl.type.kind)) return false;
		final hit: Null<HostedMembers> = _index.typing.members.declaringMember(decl, name);
		final fieldKinds: Array<String> = _shape.fieldDeclKinds ?? [];
		return hit != null && hit.members.foreach(m -> fieldKinds.contains(m.kind) && !m.isStatic && !m.hasGetter && !m.isDynamic);
	}

	/** The constructors of the enum a value of `type` is one of, declared in a source or, failing one, compiled. */
	private function constructorsOf(type: SlotType): Null<Array<EnumConstructor>> {
		final decl: Null<ResolvedType> = enumOf(type);
		if (decl != null) return [ for (m in decl.type.members) { name: m.name, arity: m.paramTypeSources.length } ];
		final compiled: Null<Array<CompiledConstructor>> = compiledEnumOf(type);
		return compiled == null ? null : [ for (c in compiled) { name: c.name, arity: c.args.length } ];
	}

	/** What parameter `at` of the constructor `ctor` holds on a value of `expected`, an enum only the compiler declares. */
	private function compiledSlotOf(expected: SlotType, ctor: String, at: Int): Null<SlotType> {
		final info: Null<CompiledConstructor> = compiledEnumOf(expected)?.find(c -> c.name == ctor);
		final arg: Null<CompiledArgument> = info?.args[at];
		return arg == null ? null : {
			source: arg.type,
			scope: null,
			argsUnread: false,
			optional: arg.optional ? Optional : Required
		};
	}

	/**
	 * What the compiler declared the nominal type a value of `type` is, when no declaration of the index states it, as for a
	 * type a macro defines: null with no facts, or for a type a source declares.
	 */
	private function compiledOf(type: SlotType): Null<CompiledDeclaration> {
		final facts: FactsOracle = _facts ?? return null;
		final path: String = nominalOf(type) ?? return null;
		return declarationOf(path, type.scope) != null ? null : facts.compiledDeclaration(path);
	}

	/** The constructors of the enum only the compiler declares a value of `type` to be one of. */
	private function compiledEnumOf(type: SlotType): Null<Array<CompiledConstructor>> {
		return switch compiledOf(type) {
			case Enumeration(constructors): constructors;
			case _: null;
		};
	}

	/** The fields of the structure a type only the compiler declares names, for a value of `type`. */
	private function compiledStructure(type: SlotType): Null<Array<TypeField>> {
		return switch compiledOf(type) {
			case Alias(target):
				switch _typeSyntax(target)?.shape {
					case Structure(fields): fields;
					case _: null;
				}
			case _: null;
		};
	}

	/**
	 * Whether a slot of `type`, which only the compiler declares, lends no
	 * constant named `name`, as `declarationHolds` reads a declared one.
	 */
	private function compiledHolds(type: SlotType, name: String): Bool {
		return switch compiledOf(type) {
			case Enumeration(constructors): !constructors.exists(c -> c.name == name);
			case Alias(_): compiledStructure(type) != null;
			case null: false;
		};
	}

	/** Whether the written type `source` is a nominal one that is no built-in value type and that no declaration of the index states. */
	private function undeclared(source: String): Bool {
		final syntax: Null<TypeSyntax> = _typeSyntax(NominalTypes.unwrapNullable(source, wrappers(), _typeSyntax));
		return switch syntax?.shape {
			case Nominal(path, _):
				!CasePatterns.isBuiltinValueType(path, _shape) && declarationOf(path, null) == null;
			case _: false;
		};
	}

	/** The type the compiler gave the expression `node`, spelled as source; null with no facts, or when they name none. */
	private function compiledTypeOf(node: QueryNode): Null<String> {
		final facts: Null<FactsOracle> = _facts;
		final span: Null<Span> = node.span;
		if (facts == null || span == null) return null;
		return switch facts.expressionType(_file, span) {
			case Typed(type): type;
			case Declined(_): null;
		};
	}

	/** Whether the compiler declared a local at `target`, a bare name in a pattern, of the type `slot` holds. */
	private function declaredLocal(target: QueryNode, slot: SlotType): Bool {
		final facts: FactsOracle = _facts ?? return false;
		final span: Span = target.span ?? return false;
		final name: String = target.name ?? return false;
		return switch facts.localType(_file, span, name, span.to) {
			case Typed(type): type == slot.source;
			case Declined(_): false;
		};
	}

}
