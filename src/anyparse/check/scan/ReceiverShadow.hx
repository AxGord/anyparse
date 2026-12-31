package anyparse.check.scan;

import anyparse.check.common.control.BranchChain;
import anyparse.query.ArgumentSlots.ArgumentFit;
import anyparse.query.BoolExprShape;
import anyparse.query.MemberLookup;
import anyparse.query.NominalTypes;
import anyparse.query.RefactorSupport;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;
import anyparse.query.TypeNameBinding;
import anyparse.query.TypeResolver;

/** What the receiver's own type says about spelling a static function as an extension call on it. */
enum abstract ReceiverVerdict(Int) {

	/** The type provably has no member of the method's name: an extension call binds the static function. */
	final Free = 0;

	/** The type or a supertype declares a member of that name; an instance member wins over a static extension. */
	final Shadowed = 1;

	/** The receiver is `Dynamic`: the extension call compiles and dispatches nothing at run time. */
	final DynamicReceiver = 2;

	/** The receiver's type is not resolved, or no index is at hand. */
	final UnresolvedReceiver = 3;

	/** The type's member closure is not readable (a supertype outside the index, an alias, a `@:forward` abstract, `@:using`). */
	final UnresolvedClosure = 4;

}

/** One file's receiver-typing context, built once and asked for every receiver of the file. */
typedef ReceiverTyping = {

	final shape: RefShape;
	final root: QueryNode;
	final file: String;
	final symbols: () -> Null<SymbolIndex>;
	final declaredTypes: Map<Int, String>;
	final chain: ChainTypeContext;

	/** The file's declaration binder, built on first demand; null with no index. */
	final binder: () -> Null<OperandBinder>;

}

/** A receiver's resolved nominal type (null when unresolved) and what it says about the method. */
typedef ReceiverJudgement = { final nominal: Null<String>; final verdict: ReceiverVerdict; }

/**
 * The one answer to "may this call be spelled `recv.member(…)` — does the receiver's own type already declare `member`".
 *
 * Haxe binds an instance member before a static extension, so `Lambda.map(arr, f)` → `arr.map(f)` silently calls
 * `Array.map` where the type declares the name. The receiver's nominal type is read through the deep mode of
 * `NominalTypes.expressionTypeNominal`, for an identifier, a field path, a call and a string literal; where that reads none,
 * the declaration `OperandBinder` binds the expression to answers (`declarationsOf`). Every rule that spells an extension
 * call (`prefer-static-extension`, `prefer-helper`) asks here, and `PostfixReceiver` how the receiver is written there.
 */
@:nullSafety(Strict) final class ReceiverShadow {

	/** The typing context of `file`: the declared types and the chain context are built once per file. */
	public static function typingOf(
		typed: TypeInfoProvider, plugin: GrammarPlugin, root: QueryNode, source: String, file: String, symbols: () -> Null<SymbolIndex>
	): ReceiverTyping {
		var binder: Null<OperandBinder> = null;
		return {
			shape: plugin.refShape(),
			root: root,
			file: file,
			symbols: symbols,
			declaredTypes: typed.declaredTypes(source),
			chain: {
				declaredTypeSources: typed.declaredTypeSources(source),
				source: source,
				typeSyntax: plugin.typeSyntax,
				constructs: plugin.constructs()
			},
			binder: () -> {
				final index: Null<SymbolIndex> = symbols();
				binder ??= index == null ? null : OperandBinder.forFile(plugin, file, source, root, index);
			}
		};
	}

	/** What `recv`'s type says about a call of `method`, a static of the module `module`, at byte `at` spelled as an extension. */
	public static function judge(recv: QueryNode, module: String, method: String, typing: ReceiverTyping, at: Int): ReceiverJudgement {
		final nominal: Null<String> = nominalOf(recv, typing);
		final index: Null<SymbolIndex> = typing.symbols();
		if (nominal != null) return {
			nominal: nominal,
			verdict: if (nominal == typing.shape.rawDynamicTypeName)
				ReceiverVerdict.DynamicReceiver
			else if (index == null)
				ReceiverVerdict.UnresolvedReceiver
			else
				verdictFor(nominal, method, typing, index, at)
		};
		if (index == null) return { nominal: null, verdict: ReceiverVerdict.UnresolvedReceiver };
		final decls: Array<ResolvedType> = declarationsOf(recv, typing, index);
		return decls.length == 0
			? { nominal: null, verdict: ReceiverVerdict.UnresolvedReceiver }
			: { nominal: decls[0].type.name, verdict: agreed(decls.map(argumentVerdict.bind(_, module, method, typing.shape, index))) };
	}

	/**
	 * `declarationVerdict`, where a type every static `method` of `module` passes over is no `Free` one, nor one a call of it may
	 * convert by an abstract's `@:to` or `@:from` member: an extension access converts nothing, so it would not compile or would
	 * take another value.
	 */
	private static function argumentVerdict(
		decl: ResolvedType, module: String, method: String, shape: RefShape, index: SymbolIndex
	): ReceiverVerdict {
		final verdict: ReceiverVerdict = declarationVerdict(decl, method, shape, index);
		return verdict == ReceiverVerdict.Free && passedOverOrConverted(decl, module, method, index)
			? ReceiverVerdict.UnresolvedClosure : verdict;
	}

	/**
	 * Whether every static `method` of `module` passes `decl` over, or a call of one may convert it; also where the index holds
	 * no such static to read.
	 */
	private static function passedOverOrConverted(decl: ResolvedType, module: String, method: String, index: SymbolIndex): Bool {
		final given: ResolvedType = index.typing.ancestors.aliasEnd(decl) ?? decl;
		final hosts: Array<ResolvedType> = index.typing.extensions.usingHosts(module)?.types ?? [];
		final declaring: Array<ResolvedType> = hosts.filter(host -> host.type.members.exists(m -> m.name == method));
		return declaring.length == 0 || index.typing.extensions.offers(module, decl, method) == ArgumentFit.Misfits || declaring.exists(
			host -> host.type.members.exists(m -> m.name == method && index.typing.casts.mayConvertFirst(given, m, host))
		);
	}

	private static function verdictFor(
		receiverType: String, method: String, typing: ReceiverTyping, index: SymbolIndex, at: Int
	): ReceiverVerdict {
		final members: MemberLookup = index.typing.members;
		if (members.memberShadowsExtension(receiverType, method)) return ReceiverVerdict.Shadowed;
		final start: Null<ResolvedType> = index.refs.resolveStartType(receiverType, typing.file, at);
		if (start == null) return ReceiverVerdict.UnresolvedClosure;
		final verdict: ReceiverVerdict = declarationVerdict(start, method, typing.shape, index);
		// a member only an alias reaches keeps the site a report: the name the reader sees declares none
		return verdict == ReceiverVerdict.Shadowed ? ReceiverVerdict.UnresolvedClosure : verdict;
	}

	private static function nominalOf(recv: QueryNode, typing: ReceiverTyping): Null<String> {
		final shape: RefShape = typing.shape;
		if (
			!(shape.stringLiteralKinds ?? []).contains(recv.kind)
			&& recv.kind != shape.identKind && recv.kind != shape.fieldAccessKind && recv.kind != shape.callKind
		)
			return null;
		final selfText: Null<String> = shape.selfReferenceText;
		final span: Null<Span> = recv.span;
		// a bare `this` outside an abstract body stays unresolved (the type doc); inside one it is the underlying value
		if (recv.kind == shape.identKind && selfText != null && recv.name == selfText) {
			final decl: Null<TypeDeclMatch> = span == null ? null : TypeResolver.enclosingTypeDecl(typing.root, span);
			if (decl == null || !(shape.underlyingThisTypeKinds ?? []).contains(decl.kind)) return null;
		}
		final nominal: Null<String> = NominalTypes.expressionTypeNominal(
			recv, typing.root, shape, typing.declaredTypes, typing.symbols(), typing.file, typing.chain
		);
		// `Dynamic` is answered as itself (the caller drops it) before any nullable wrapper it may also be listed as
		return nominal != null && nominal != shape.rawDynamicTypeName && (shape.nullableWrapperTypeNames ?? []).contains(nominal)
			? null : nominal;
	}

	/**
	 * What the declaration `decl` says about `method`, its aliases followed: one that ends at the dynamic type is a `Dynamic`
	 * receiver, and one that ends at another nullable wrapper is unreadable, since the wrapped type hosts the members.
	 */
	private static function declarationVerdict(decl: ResolvedType, method: String, shape: RefShape, index: SymbolIndex): ReceiverVerdict {
		final members: MemberLookup = index.typing.members;
		final end: Null<ResolvedType> = index.typing.ancestors.aliasEnd(decl);
		return if (end == null)
			ReceiverVerdict.UnresolvedClosure
		else if (end.type.name == shape.rawDynamicTypeName)
			ReceiverVerdict.DynamicReceiver
		else if ((shape.nullableWrapperTypeNames ?? []).contains(end.type.name))
			ReceiverVerdict.UnresolvedClosure
		else if (members.declaringMember(end, method) != null)
			ReceiverVerdict.Shadowed
		// a closure this reads whole declares every member it has, and it declares no `method`
		else if (members.declarationFreeOfExtensionTypes(end))
			ReceiverVerdict.Free
		else
			ReceiverVerdict.UnresolvedClosure;
	}

	/** The one verdict every declaration a receiver may be of gives, or `UnresolvedClosure` when two of them differ. */
	private static function agreed(verdicts: Array<ReceiverVerdict>): ReceiverVerdict {
		return verdicts.exists(v -> v != verdicts[0]) ? ReceiverVerdict.UnresolvedClosure : verdicts[0];
	}

	/**
	 * The declarations the type of `value` binds to, for a receiver whose nominal is not read: what `OperandBinder` gives it
	 * — a field an `@:op(a.b)` resolver answers, a field of a call's result — or, of a ternary, what both branches give when
	 * that is one declaration with no type parameters, whose arguments the branches could differ in. None when unproven, and
	 * for an identifier: `nominalOf` reads one, and what it leaves open is the compiler facts' to prove.
	 */
	private static function declarationsOf(value: QueryNode, typing: ReceiverTyping, index: SymbolIndex): Array<ResolvedType> {
		final shape: RefShape = typing.shape;
		if (value.kind == shape.ternaryKind) {
			final then: Array<ResolvedType> = branchDeclarationsOf(BranchChain.thenOf(value), typing, index);
			final other: Array<ResolvedType> = branchDeclarationsOf(BranchChain.elseBranch(value), typing, index);
			return then.length == 1 && then[0].type.typeParamArity == 0 && TypeNameBinding.sameDecls(then, other) ? then : [];
		}
		if (value.kind == shape.identKind) return [];
		return switch typing.binder()?.tierOf(value) {
			case Bound(decls): decls;
			case null, Free, Unknown: [];
		};
	}

	/** `declarationsOf` of a ternary's branch: the declaration of its nominal where that is read. */
	private static function branchDeclarationsOf(branch: QueryNode, typing: ReceiverTyping, index: SymbolIndex): Array<ResolvedType> {
		final bare: QueryNode = BoolExprShape.unwrapParens(branch, typing.shape.parenKind);
		final nominal: Null<String> = nominalOf(bare, typing);
		if (nominal == null) return declarationsOf(bare, typing, index);
		final decl: Null<ResolvedType> = index.refs.resolveStartType(nominal, typing.file, bare.span?.from);
		return decl == null ? [] : [decl];
	}

}
