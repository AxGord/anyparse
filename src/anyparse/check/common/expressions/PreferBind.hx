package anyparse.check.common.expressions;

import anyparse.check.scan.CasePatternScan;
import anyparse.check.scan.CheckScan;
import anyparse.check.scan.OperandBinder;
import anyparse.query.CallSignature.ParamForm;
import anyparse.query.CallSignature.SignatureParam;
import anyparse.query.IndexScope;
import anyparse.query.Refs;
import anyparse.query.ShapeVocab;
import anyparse.query.SymbolIndex;
import anyparse.query.TreePath;
import anyparse.query.TypeInfoProvider;
import anyparse.query.TypeResolver;
import anyparse.query.TypeSyntax;
import anyparse.query.UnchangedLocal;

/** The resolved seams `PreferBind` reads in both `run` and `fix`. */
private typedef Seams = { final lambdaKind: String; final callKind: String; final shape: RefShape; };

/**
 * One file's scan: the seams, the parsed root the scope resolver binds identifiers against, the file's
 * name and source, the declared-type map keyed by binding offset, and the index a callee is proven
 * against with the `OperandBinder` over it, both built on first use.
 */
private typedef Ctx = {
	final seams: Seams;
	final root: QueryNode;
	final file: String;
	final source: String;
	final plugin: GrammarPlugin;
	final index: () -> Null<SymbolIndex>;
	final declaredTypes: Map<Int, String>;
	var binder: Null<OperandBinder>;
	var unchanged: Null<UnchangedLocal>;
};

/** What a proven callee says about the parameter at one position: whether a call may leave it out, whether it takes null. */
private typedef CalleeParam = { final optional: Bool; final nullable: Bool; };

/** A lambda proven bindable: the call it wraps, the argument positions its own parameters fill, and the callee's parameters. */
private typedef Bindable = { final call: QueryNode; final free: Array<Int>; final params: Array<CalleeParam>; };

/**
 * Flags an arrow lambda whose whole body is a single call, `() -> f(a, b)` or `(p) -> f(a, p, b)`, and rewrites it to a
 * partial application, `f.bind(a, b)` / `f.bind(a, _, b)`. The wrapper lambda is noise when every argument it does not take
 * from its own parameters is already known at the point the callback is created. `Severity.Info` (a modernization matching
 * the Haxe idiom), with an autofix.
 *
 * Only a call with at least one argument the lambda does not supply is touched. Each lambda parameter must be a plain
 * untyped one that is ONE whole argument, once, in the lambda's order, and read nowhere else in the call; its slot becomes
 * `_`. A trailing `_` is dropped, except over a parameter the callee lets a call leave out (`?p`, `p = v`): `bind` would
 * then type the callback with one parameter fewer. A reordered, repeated, nested or otherwise read parameter, a typed or
 * optional one, a call whose arguments are all supplied by the lambda (an eta-reduction, another rewrite), a block body and
 * a zero-argument `() -> f()` are left alone.
 *
 * ## Evaluation time
 *
 * `.bind` evaluates the callee's receiver and every bound argument when the callback is CREATED, the lambda when it is
 * CALLED. The rewrite is therefore made only when each of them is certain to hold the same value at both moments and to
 * cost nothing to evaluate — a positive criterion, not a list of refused shapes:
 *
 * - a bound argument is a literal (an interpolation-free string, a negated number included), or a bare identifier bound to a
 *   local or parameter that nothing WRITES once the callback exists (all writes precede it, none in a loop around it or by
 *   another closure). A field (bare or `this.x`), a static, a call or any computed value is refused: a field may change
 *   between the two moments, and a call would move its side effect. A nullable binding (`Null<T>`, an optional parameter,
 *   a `null`-initialised local) is accepted only into a callee parameter that is itself nullable — null safety rejects it
 *   as a `bind` argument otherwise (`Cannot assign nullable value here`). A binding with no written type passes as a typed
 *   one does;
 * - the callee is PROVEN to be a plain method through the `SymbolIndex`: a bare name or `this.m` declared by the enclosing
 *   type, `local.m` over a local passing the argument test, or `Type.m` on a type name — each naming exactly one
 *   declaration, a method rather than a function-typed `var` / `final`, not `dynamic`, a macro, generic, `inline` together
 *   with `extern`, or one of several overloads, and of a non-extern type from the project's own roots. An abstract's
 *   INSTANCE method reached through an implicit `this` is refused (an abstract may reassign `this`). A local function is
 *   accepted as it stands. Anything the index cannot answer is refused.
 *
 * ## Grammar-agnostic
 *
 * The lambda kind comes from `RefShape.parenLambdaKind` and the call kind from `callKind` (either unset → no-op). The
 * outermost matching lambda is flagged and not descended into, so a nested `() -> f(() -> g(1))` yields one
 * non-overlapping fix per `--fix` iteration.
 */
@:nullSafety(Strict)
final class PreferBind extends RuleBase {

	private static inline final RULE_ID: String = 'prefer-bind';

	public function new() {
		super(RULE_ID, 'a (p) -> f(a, p) wrapper lambda replaceable with f.bind(a, _)', RuleCategory.Expressions);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final index: String -> Null<SymbolIndex> = coveringIndex(files, plugin);
		return RunScan.collectWith(files, plugin, resolveSeams(plugin), (entry, tree, seams, violations) -> {
			for (m in matches(tree, entry.file, entry.source, seams, plugin, index)) violations.push({
				file: entry.file,
				span: m.span,
				rule: RULE_ID,
				severity: Severity.Info,
				message: 'this wrapper lambda can be f.bind(...)'
			});
		});
	}

	/** Rewrite each flagged `() -> callee(args)` to `callee.bind(args)`. */
	public function fix(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<{ span: Span, text: String }> {
		final seams: Null<Seams> = resolveSeams(plugin);
		if (seams == null) return [];
		final file: String = violations.length == 0 ? '' : violations[0].file;
		final scope: String -> Null<SymbolIndex> = coveringIndex([{ file: file, source: source }], plugin, index);
		return CheckScan.applyTextMatches(plugin, source, violations, (tree, text) -> matches(tree, file, text, seams, plugin, scope));
	}

	/**
	 * The partial application of a call in `tree`, for a rule that spells another callback as one: given the call and the
	 * index of the argument the callback itself supplies, `bindSpelling`'s text when the callee and every other argument
	 * pass the proof a `() -> f(a, b)` wrapper does — the same value at creation and at each call, at no cost — else
	 * null. The supplied argument is the caller's to prove. Null when the grammar lacks the seams.
	 */
	public static function partialApplication(
		tree: QueryNode, file: String, source: String, plugin: GrammarPlugin, index: String -> Null<SymbolIndex>
	): Null<(QueryNode, Int) -> Null<String>> {
		final seams: Null<Seams> = resolveSeams(plugin);
		if (seams == null) return null;
		final ctx: Ctx = contextOf(tree, file, source, seams, plugin, index);
		final callKind: String = seams.callKind;
		return (call, free) -> {
			if (call.kind != callKind || free < 0 || free >= call.children.length - 1) return null;
			final params: Null<Array<CalleeParam>> = provenParams(call, call, [free], ctx);
			return params == null ? null : bindSpelling(call, [free], params, source);
		};
	}

	/**
	 * A memoised index lookup that COVERS the file asked about: the plugin's resolution scope when it
	 * holds that file — the one `run` proves against, and wider than the per-pass index `--fix` hands in
	 * — else the caller's `given` index, else one built over `files`. A file outside the resolution
	 * roots would otherwise find no declarations at all and every callee would be refused.
	 */
	public static function coveringIndex(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin, ?given: SymbolIndex
	): String -> Null<SymbolIndex> {
		var wide: Null<SymbolIndex> = null;
		var widened: Bool = false;
		var own: Null<SymbolIndex> = given;
		return (file: String) -> {
			if (!widened) {
				wide = IndexScope.resolutionIndexOf(plugin);
				widened = true;
			}
			final scope: Null<SymbolIndex> = wide;
			if (scope != null && scope.fileInfo(file) != null) return scope;
			final built: SymbolIndex = own ?? IndexScope.report(files, plugin);
			own = built;
			return built;
		};
	}

	/** Every bindable lambda under `tree` with its rewrite — the outermost one of a nest only. */
	private static function matches(
		tree: QueryNode, file: String, source: String, seams: Seams, plugin: GrammarPlugin, index: String -> Null<SymbolIndex>
	): Array<{ span: Span, text: String }> {
		final out: Array<{ span: Span, text: String }> = [];
		walk(tree, source, contextOf(tree, file, source, seams, plugin, index), out);
		return out;
	}

	/** One file's `Ctx` over `tree`, the index and the operand binder left to be built on first use. */
	private static function contextOf(
		tree: QueryNode, file: String, source: String, seams: Seams, plugin: GrammarPlugin, index: String -> Null<SymbolIndex>
	): Ctx {
		final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
		return {
			seams: seams,
			root: tree,
			file: file,
			source: source,
			plugin: plugin,
			index: index.bind(file),
			declaredTypes: provider?.declaredTypes(source) ?? [],
			binder: null,
			unchanged: null
		};
	}

	private static function walk(node: QueryNode, source: String, ctx: Ctx, out: Array<{ span: Span, text: String }>): Void {
		final span: Null<Span> = node.span;
		final text: Null<String> = rewrite(node, source, ctx);
		if (span != null && text != null) {
			out.push({ span: span, text: text });
			return;
		}
		for (c in node.children) walk(c, source, ctx, out);
	}

	/**
	 * The wrapped call, the argument positions the lambda's own parameters fill and the callee's parameters when `node` is a
	 * bindable `(p, …) -> callee(arg, …)` lambda; else null.
	 */
	private static function bindableCall(node: QueryNode, ctx: Ctx): Null<Bindable> {
		final seams: Seams = ctx.seams;
		final last: Int = node.children.length - 1;
		if (node.kind != seams.lambdaKind || last < 0) return null;
		final call: QueryNode = node.children[last];
		// A callee and at least one argument that stays bound: a call of only free arguments is an eta-reduction, not a bind.
		final count: Int = call.children.length;
		if (call.kind != seams.callKind || count < 2) return null;
		final free: Null<Array<Int>> = freeSlots(node.children.slice(0, last), call, seams.shape);
		if (free == null || free.length == count - 1) return null;
		final params: Null<Array<CalleeParam>> = provenParams(call, node, free, ctx);
		return params == null ? null : { call: call, free: free, params: params };
	}

	/**
	 * The argument positions the lambda's `params` fill, in the lambda's order: each parameter is a plain untyped one that is
	 * ONE whole argument of `call` and is read nowhere else in it (callee, other arguments, nested lambdas). Null when a
	 * parameter fails that, or a position is out of order.
	 */
	private static function freeSlots(params: Array<QueryNode>, call: QueryNode, shape: RefShape): Null<Array<Int>> {
		final free: Array<Int> = [];
		for (p in params) {
			final name: Null<String> = p.name;
			final span: Null<Span> = p.span;
			// A parameter wider than its name carries a type or a default, which the bound callback would not.
			if (name == null || span == null) return null;
			if (span.to - span.from != name.length) return null;
			if (!(shape.paramKinds ?? []).contains(p.kind) || p.kind == shape.optionalParamKind) return null;
			if (reads(call, name, shape) != 1) return null;
			var at: Int = -1;
			for (i in 1...call.children.length) {
				final arg: QueryNode = call.children[i];
				if (arg.kind == shape.identKind && arg.name == name) at = i - 1;
			}
			if (at < 0 || (free.length > 0 && at < free[free.length - 1])) return null;
			free.push(at);
		}
		return free;
	}

	/** How many identifiers named `name` the subtree `node` holds. */
	private static function reads(node: QueryNode, name: String, shape: RefShape): Int {
		var count: Int = node.kind == shape.identKind && node.name == name ? 1 : 0;
		for (c in node.children) count += reads(c, name, shape);
		return count;
	}

	/**
	 * The callee's parameters when every argument of `call` outside `free` passes `stableArg` and the callee passes
	 * `calleeParams`, else null. The callee is proved last: its proof may build the index, which a computed argument never
	 * needs; a nullable argument asks it first, for the parameter it lands in.
	 */
	private static function provenParams(call: QueryNode, site: QueryNode, free: Array<Int>, ctx: Ctx): Null<Array<CalleeParam>> {
		final arity: Int = call.children.length - 1;
		var proved: Bool = false;
		var params: Null<Array<CalleeParam>> = null;
		final callee: () -> Null<Array<CalleeParam>> = () -> {
			if (!proved) {
				proved = true;
				params = calleeParams(call.children[0], site, arity, ctx);
			}
			return params;
		};
		for (i in 0...arity) {
			final acceptsNull: () -> Bool = () -> {
				final known: Null<Array<CalleeParam>> = callee();
				return known != null && known[i].nullable;
			};
			if (!free.contains(i) && !stableArg(call.children[i + 1], site, ctx, acceptsNull)) return null;
		}
		return callee();
	}

	/**
	 * Whether `arg` holds the same value when the callback is created and when it is called,
	 * and costs nothing to evaluate: a literal, or an identifier `unchangingBinding` accepts. `site` is the
	 * node where the callback is created.
	 */
	private static function stableArg(arg: QueryNode, site: QueryNode, ctx: Ctx, acceptsNull: () -> Bool): Bool {
		final shape: RefShape = ctx.seams.shape;
		final numeric: Array<String> = shape.numericLiteralKinds ?? [];
		if (numeric.contains(arg.kind) || arg.kind == shape.boolLitKind || arg.kind == shape.nullLiteralKind) return true;
		final strings: Array<String> = shape.stringLiteralKinds ?? [];
		return if (strings.contains(arg.kind))
			stringWithoutInterpolation(arg, shape)
		else if (arg.kind == shape.identKind)
			unchangingBinding(arg, site, ctx, acceptsNull)
		else
			arg.kind == shape.negationKind && arg.children.length == 1 && numeric.contains(arg.children[0].kind);
	}

	/**
	 * The callee's parameters when it is a function that cannot change between creation and call and can be closed
	 * over: a bare name or `this.m` the enclosing type declares, `local.m` over an unchanging local, or
	 * `Type.m` on a type name — each proven by `plainMethod`; or a bare name bound to a local function. Else null.
	 */
	private static function calleeParams(callee: QueryNode, site: QueryNode, arity: Int, ctx: Ctx): Null<Array<CalleeParam>> {
		final shape: RefShape = ctx.seams.shape;
		if (callee.kind == shape.identKind) return bareCalleeParams(callee, arity, ctx);
		final method: Null<String> = callee.name;
		if (callee.kind != shape.fieldAccessKind || callee.children.length != 1 || method == null) return null;
		final receiver: QueryNode = callee.children[0];
		final receiverName: Null<String> = receiver.name;
		if (receiver.kind != shape.identKind || receiverName == null) return null;
		if (receiverName == shape.selfReferenceText) return enclosingParams(callee, method, arity, ctx);
		final local: Bool = TypeResolver.identBindingFrom(receiver, ctx.root, shape) != null;
		// A bound receiver must be a local `bind` reads unchanged; an unbound one must name a type.
		if (local ? !unchangingBinding(receiver, site, ctx, () -> false) : !CasePatternScan.startsUpper(receiverName)) return null;
		final owners: Null<Array<ResolvedType>> = binderOf(ctx)?.receiverDecls(receiver);
		return owners != null && owners.length == 1 ? plainMethod(owners[0], method, !local, arity, ctx) : null;
	}

	/**
	 * A bare callee name's parameters: bound to a local function, or — bound to nothing local — a method the enclosing
	 * type itself declares. A local holding a function value is refused (its type is not a nominal one the
	 * argument test can prove), and so is a name the enclosing type does not declare: an inherited member,
	 * a static import, a module-level function.
	 */
	private static function bareCalleeParams(callee: QueryNode, arity: Int, ctx: Ctx): Null<Array<CalleeParam>> {
		final shape: RefShape = ctx.seams.shape;
		final span: Null<Span> = callee.span;
		final name: Null<String> = callee.name;
		if (name == null || span == null) return null;
		final binding: Null<QueryNode> = TypeResolver.bindingNodeFrom(name, span, ctx.root, shape);
		return if (binding != null && (shape.localFunctionKinds ?? []).contains(binding.kind))
			localFunctionParams(binding, arity, shape)
		else if (binding == null || !isLocalOrParam(binding.kind, shape))
			enclosingParams(callee, name, arity, ctx)
		else
			null;
	}

	/** The parameters of the local function `fn` when it takes exactly `arity` and none is the rest parameter; else null. */
	private static function localFunctionParams(fn: QueryNode, arity: Int, shape: RefShape): Null<Array<CalleeParam>> {
		if (!takesArity(fn, arity, shape)) return null;
		final typeKinds: Array<String> = shape.declTypeChildKinds ?? [];
		return ([ for (p in fn.children) if ((shape.paramKinds ?? []).contains(p.kind)) {
			final optional: Bool = p.kind == shape.optionalParamKind;
			{ optional: optional || p.children.exists(c -> !typeKinds.contains(c.kind)), nullable: optional };
		} ]: Array<CalleeParam>);
	}

	/** The parameters of `name` when the type enclosing `node` declares it as a `plainMethod`, static or not; else null. */
	private static function enclosingParams(node: QueryNode, name: String, arity: Int, ctx: Ctx): Null<Array<CalleeParam>> {
		final span: Null<Span> = node.span;
		final index: Null<SymbolIndex> = ctx.index();
		final fi: Null<FileInfo> = index?.fileInfo(ctx.file);
		if (span == null || fi == null) return null;
		final file: FileInfo = fi;
		final found: Null<TypeDeclInfo> = fi.types.find(t -> t.span.from <= span.from && span.to <= t.span.to);
		if (found == null) return null;
		final owner: TypeDeclInfo = found;
		// Called through an implicit `this`, an ABSTRACT's instance method is bound to the value `this`
		// holds NOW, and an abstract may reassign `this` before the call; a class `this` never changes.
		final abstractSelf: Bool = (ctx.seams.shape.underlyingThisTypeKinds ?? []).contains(owner.kind);
		return plainMethod({ type: owner, file: file }, name, abstractSelf ? true : null, arity, ctx);
	}

	/**
	 * Whether `owner` declares `name` exactly once, as a method `bind` can close over and nothing can rebind:
	 * a function member (not a function-typed `var` / `final` field), outside any `#if`, and not `dynamic`,
	 * a macro, generic, one of several overloads (by modifier or `@:overload`), or `extern inline`. The
	 * owner must be a non-extern type from the project's own roots, and the one signature it has takes `arity` parameters
	 * (an optional one the call leaves out stays in the bound function's type): a library or standard-library
	 * declaration is one view among the target's overrides (`std/js/_std` makes `String.charCodeAt`
	 * `extern inline`, which has no closure). `isStatic`, when given, is what the access demands.
	 */
	private static function plainMethod(
		owner: ResolvedType, name: String, isStatic: Null<Bool>, arity: Int, ctx: Ctx
	): Null<Array<CalleeParam>> {
		final shape: RefShape = ctx.seams.shape;
		final members: Array<MemberInfo> = owner.type.members.filter(m -> m.name == name);
		if (members.length != 1) return null;
		final m: MemberInfo = members[0];
		final index: Null<SymbolIndex> = ctx.index();
		final plain: Bool = index != null
			&& !index.isThirdParty(owner.file.file)
			&& !owner.type.isExtern
			&& closesOver(m, arity, shape)
			&& (isStatic == null || isStatic == m.isStatic);
		return plain ? m.signatures[0].params.map(p -> calleeParamOf(p, ctx)) : null;
	}

	/** Whether the member `m` is a function with one signature of `arity` parameters that nothing can rebind and `bind` can close over. */
	private static function closesOver(m: MemberInfo, arity: Int, shape: RefShape): Bool {
		final generic: Null<String> = shape.genericFunctionMetaName;
		return (shape.functionKinds ?? []).contains(m.kind)
			&& !m.guarded && !m.isDynamic && !m.isMacro && !m.isOverload && !m.hasOverloadMeta
			&& !(m.isInline && m.isExtern)
			&& m.signatures.length == 1
			&& m.signatures[0].params.length == arity
			&& !m.signatures[0].params.exists(p -> p.form == ParamForm.Rest)
			&& (generic == null || !m.metaNames.contains(generic));
	}

	/** The parameter a signature declares: optional when a call may leave it out, nullable when `?` or its written type admits null. */
	private static function calleeParamOf(param: SignatureParam, ctx: Ctx): CalleeParam {
		final written: Null<String> = param.type;
		final syntax: Null<TypeSyntax> = written == null ? null : ctx.plugin.typeSyntax(written);
		final wrappers: Array<String> = ctx.seams.shape.nullableWrapperTypeNames ?? [];
		final admitsNull: Bool = switch syntax?.shape {
			case Nominal(path, _): wrappers.contains(path);
			case _: false;
		};
		return {
			optional: param.form == ParamForm.Optional || param.form == ParamForm.Defaulted,
			nullable: param.form == ParamForm.Optional || admitsNull
		};
	}

	/** The file's `OperandBinder`, built on first use; null when the grammar supplies no type information or the index is missing. */
	private static function binderOf(ctx: Ctx): Null<OperandBinder> {
		final built: Null<OperandBinder> = ctx.binder;
		if (built != null) return built;
		final index: Null<SymbolIndex> = ctx.index();
		final binder: Null<OperandBinder> = index == null ? null : OperandBinder.forFile(ctx.plugin, ctx.file, ctx.source, ctx.root, index);
		ctx.binder = binder;
		return binder;
	}

	/**
	 * Whether the identifier `ident` is bound to a local or parameter that nothing writes once the callback
	 * is created at `site` (`writesSettled`) and whose declared type is written, nominal and non-nullable — so
	 * the value `bind` captures at creation is the one the lambda would read at the call. A field (resolved or not)
	 * or a static is refused: it may change in between. A nullable binding is refused too, since null
	 * safety narrows a capture the compiler sees inside the lambda but rejects it as an argument.
	 */
	private static function unchangingBinding(ident: QueryNode, site: QueryNode, ctx: Ctx, acceptsNull: () -> Bool): Bool {
		final shape: RefShape = ctx.seams.shape;
		final name: Null<String> = ident.name;
		final span: Null<Span> = ident.span;
		if (name == null || span == null) return false;
		final binding: Null<QueryNode> = TypeResolver.bindingNodeFrom(name, span, ctx.root, shape);
		final from: Null<Int> = binding?.span?.from;
		if (binding == null || from == null || !isLocalOrParam(binding.kind, shape)) return false;
		final declared: Null<String> = ctx.declaredTypes[from];
		final optionalKind: Null<String> = shape.optionalParamKind;
		final nullKind: Null<String> = shape.nullLiteralKind;
		final nullable: Bool = isNullableWrapper(declared, shape)
			|| (optionalKind != null && TypeResolver.bindingIsOptionalParam(ctx.root, from, optionalKind))
			|| (
				nullKind != null
				&& TypeResolver.bindingIsNullInitialised(ctx.root, from, TypeResolver.valueBinderDeclKinds(shape), nullKind)
			);
		return (!nullable || acceptsNull()) && (
			!Refs.find(name, ctx.root, shape).exists(hit -> hit.kind == RefKind.Write && hit.bindingSpan?.from == from)
			|| writesSettled(ident, from, site, ctx)
		);
	}

	/** Whether the written outer type `name` is one of the grammar's nullable wrappers (`Null`, `Dynamic`, `Any`). */
	private static function isNullableWrapper(name: Null<String>, shape: RefShape): Bool {
		return name != null && (shape.nullableWrapperTypeNames ?? []).contains(name);
	}

	/**
	 * Whether every write of the local bound at offset `binding` happens before the callback is created at `site`: the
	 * identifier holds in the rest of the function declaring the binding (`UnchangedLocal.holds`, which also refuses a
	 * write by another closure), widened back to the start of the outermost loop around `site` inside that function that
	 * does not declare the binding — a write in such a loop runs again after the callback exists.
	 */
	private static function writesSettled(ident: QueryNode, binding: Int, site: QueryNode, ctx: Ctx): Bool {
		final shape: RefShape = ctx.seams.shape;
		final path: Null<Array<QueryNode>> = TreePath.pathTo(ctx.root, site);
		final siteSpan: Null<Span> = site.span;
		if (path == null || siteSpan == null) return false;
		final functions: Array<String> = ShapeVocab.functionLikeKinds(shape);
		final loops: Array<String> = ShapeVocab.loopKinds(shape);
		var declaringEnd: Int = -1;
		var from: Int = siteSpan.from;
		for (n in path) {
			final span: Null<Span> = n.span;
			if (span == null || n == site) continue;
			final holdsBinding: Bool = span.from <= binding && binding < span.to;
			if (functions.contains(n.kind) && holdsBinding) {
				declaringEnd = span.to;
				from = siteSpan.from;
			} else if (declaringEnd >= 0 && loops.contains(n.kind) && !holdsBinding) {
				from = Std.int(Math.min(from, span.from));
			}
		}
		if (declaringEnd < 0) return false;
		final unchanged: UnchangedLocal = ctx.unchanged ?? new UnchangedLocal(ctx.root, shape);
		ctx.unchanged = unchanged;
		return unchanged.holds(ident, new Span(from, declaringEnd));
	}

	/** Whether a declaration of `kind` binds a local or a parameter — not a field, whose value any code may change. */
	private static function isLocalOrParam(kind: String, shape: RefShape): Bool {
		return ShapeVocab.localOrParamKinds(shape).contains(kind);
	}

	/** Whether a string-literal node carries no interpolation (every child, if any, is plain literal text). */
	private static function stringWithoutInterpolation(arg: QueryNode, shape: RefShape): Bool {
		final plain: Array<String> = shape.stringInterpInertSegmentKinds ?? [];
		final text: Null<String> = shape.stringInterpTextKind;
		return arg.children.foreach(c -> c.kind == text || plain.contains(c.kind));
	}

	/** `callee.bind(arg, _, …)` built from the lambda's wrapped call, or null if it is not bindable. */
	private static function rewrite(node: QueryNode, source: String, ctx: Ctx): Null<String> {
		final bindable: Null<Bindable> = bindableCall(node, ctx);
		return bindable == null ? null : bindSpelling(bindable.call, bindable.free, bindable.params, source);
	}

	/**
	 * `callee.bind(arg, …)` spelled from `call`'s own text, the arguments at `free` (indices among the arguments) left to the
	 * caller of the bound function: `_` in their slots, a trailing one dropped unless the callee's parameter there is one a
	 * call may leave out (the bound function would then take one parameter fewer), and the bare callee when nothing is
	 * left. Null when a node carries no span.
	 */
	private static function bindSpelling(call: QueryNode, free: Array<Int>, params: Array<CalleeParam>, source: String): Null<String> {
		final calleeSpan: Null<Span> = call.children[0].span;
		if (calleeSpan == null) return null;
		final callee: String = source.substring(calleeSpan.from, calleeSpan.to);
		final args: Array<String> = [];
		for (i in 1...call.children.length) {
			final argSpan: Null<Span> = call.children[i].span;
			if (argSpan == null) return null;
			args.push(free.contains(i - 1) ? '_' : source.substring(argSpan.from, argSpan.to));
		}
		while (args.length > 0 && free.contains(args.length - 1) && !params[args.length - 1].optional) args.pop();
		return args.length == 0 ? callee : '$callee.bind(${args.join(', ')})';
	}

	/** Resolve the lambda / call seam kinds, or null when either is unset. */
	private static function resolveSeams(plugin: GrammarPlugin): Null<Seams> {
		final shape: RefShape = plugin.refShape();
		final lambdaKind: Null<String> = shape.parenLambdaKind;
		if (lambdaKind == null) return null;
		final callKind: Null<String> = shape.callKind;
		return callKind == null ? null : { lambdaKind: lambdaKind, callKind: callKind, shape: shape };
	}

	/** Whether the local function `fn` takes exactly `arity` parameters and none of them is the rest parameter. */
	private static function takesArity(fn: QueryNode, arity: Int, shape: RefShape): Bool {
		final params: Array<QueryNode> = fn.children.filter(c -> (shape.paramKinds ?? []).contains(c.kind));
		return params.length == arity && !fn.children.exists(c -> c.kind == shape.restParamKind);
	}

}
