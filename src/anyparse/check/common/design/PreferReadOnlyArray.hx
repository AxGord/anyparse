package anyparse.check.common.design;

import anyparse.check.Check.ConfigAware;
import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.GroupedEdit;
import anyparse.check.Check.GroupedFix;
import anyparse.check.Check.OptionKeyed;
import anyparse.check.Check.RiskyFix;
import anyparse.check.LintConfig;
import anyparse.check.scan.CheckScan;
import anyparse.query.IndexScope;
import anyparse.query.MemberKinds;
import anyparse.query.MemberReach;
import anyparse.query.ParseGate;
import anyparse.query.ReachLiveness;
import anyparse.query.RefactorSupport;
import anyparse.query.SourceText;
import anyparse.query.StringFold.StringFoldSupport;
import anyparse.query.StringFold.StringLiteral;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeInfoProvider;
import anyparse.query.TypeRefPrinter;
import anyparse.query.TypeSyntax;
import anyparse.query.TypingService.BareBinding;
import anyparse.query.UnseenCode;

using StringTools;
using anyparse.util.Groups;

/** What the grammar names that the rule reads, resolved once per run. */
private typedef Seams = {

	final arrayNames: Array<String>;
	final readOnly: String;
	final readOnlyNames: Array<String>;

	/** What `UnseenCode.handed` reads: the storage a call hands to code that may change it. */
	final shape: RefShape;

	final mutators: Array<String>;
	final classKinds: Array<String>;
	final finalClassKind: Null<String>;
	final containerKinds: Array<String>;
	final sealingMetaNames: Array<String>;
	final interfaceKinds: Array<String>;
	final aliasKind: Null<String>;
	final anonKind: Null<String>;
	final fieldKinds: Array<String>;
	final functionKinds: Array<String>;
	final localFunctionKinds: Array<String>;
	final paramKinds: Array<String>;
	final localKinds: Array<String>;
	final typeKinds: Array<String>;
	final shortFieldKinds: Array<String>;
	final longFieldKinds: Array<String>;
	final typeRefKinds: Array<String>;
	final leadKinds: Array<String>;
	final publicKind: Null<String>;
	final privateKind: Null<String>;
	final overrideKind: Null<String>;
	final externKind: Null<String>;
	final pinningMetaNames: Array<String>;
	final conditionalKinds: Array<String>;
	final writeKinds: Array<String>;
	final accessKind: String;
	final indexKind: Null<String>;
	final callKind: String;
	final newKind: Null<String>;
	final constructorName: Null<String>;
	final identKind: String;
	final parenKind: Null<String>;
	final castKinds: Array<String>;
	final reflectiveCalls: Map<String, Int>;
	final fold: Null<StringFoldSupport>;
	final lambdaKinds: Array<String>;
	final coalesceKind: Null<String>;
	final ternaryKind: Null<String>;
	final returnKinds: Array<String>;
	final typedCastKinds: Array<String>;
	final arrayLiteralKind: Null<String>;
	final nullKind: Null<String>;
	final mapEntryKind: Null<String>;
	final objectFieldKind: Null<String>;
	final noBodyKind: Null<String>;
	final accessorPrefixes: Array<String>;
	final bindMethods: Array<String>;
	final typeSyntax: TypeSyntaxReader;

}

/**
 * What a scope does with a name: the names it changes an array through — a value of the name (`names`), or what a call of
 * the name returns (`calls`) — the slots a value of the name is handed to (`flows`), the slots what a call of the name
 * returns is handed to (`returns`), and the functions it calls (`called`). A lambda handed to a callback position adds the
 * slots its parameter's array goes on to (`callbacks`, by callback group), or refuses the group outright (`vetoed`, by group
 * or by the argument position a value other than a lambda fills). A name a value is assigned to (`assigned`) is, when a
 * function bears it, a dynamic method whose type every function assigned to it must match.
 */
private typedef Mutations = {
	final names: Map<String, Bool>;
	final calls: Map<String, Bool>;
	final flows: Map<String, Array<String>>;
	final returns: Map<String, Array<String>>;
	final called: Map<String, Bool>;
	final callbacks: Map<String, Array<String>>;
	final vetoed: Map<String, Bool>;
	final assigned: Map<String, Bool>;
}

/** What the whole run says of a name: an array it changes, a member a sibling declaration must match, code no build compiles. */
private typedef RunFacts = { final mutated: Mutations; final contracts: Map<String, Bool>; final unverified: Map<String, Bool>; }

/**
 * One file of the run as the walk of its declarations reads it: `reach` proves what its functions hand out, `symbols`
 * resolves the names it writes, each built when a return type first asks.
 */
private typedef FileCtx = {
	final file: String;
	final source: String;
	final closedWorld: Bool;
	final facts: RunFacts;
	final reach: () -> MemberReach;
	final symbols: () -> Null<SymbolIndex>;
}

/**
 * The heads a finding rewrites — the array type's name in a flagged declaration, or, when it `widens`, the read-only
 * type's in a return type and in every local it returns — and whether the declaration RECEIVES a value (a parameter, a
 * return type).
 */
private typedef Plan = { final heads: Array<Span>; final sink: Bool; final widens: Bool; }

/** A parameter of a function type that is the array type: its position, its name when written, its type's span and its head. */
private typedef CallbackParam = {
	final index: Int;
	final name: Null<String>;
	final at: Span;
	final head: Span;
}

/**
 * The one answer to "where does the array a name holds go in a scope": the names an array is changed through, and the
 * slots a value — named, or what a call returns — or a lambda's parameter is handed to. The slot names it spells are the
 * ones `PreferReadOnlyArray` declares, so a flow meets the declaration it fills by name.
 */
@:nullSafety(Strict) private final class ArrayFlows {

	/** The slot no declaration fills — an array element, what a lambda evaluates to — so a value handed to it is never proved. */
	public static final UNDECLARED: String = '?';

	/**
	 * Record into `into` every name an array is changed through under `node`: the receiver of a mutating method, the target of
	 * an index or field write, the owner of an element or field handed to unseen code (`UnseenCode.handed`), a cast or
	 * type-checked operand, a literal key of a reflective call, and a call whose result is one of those.
	 * A `return` under `node` hands its value to `result`, unless a function under `node` encloses it.
	 */
	public static function collectMutations(node: QueryNode, source: String, seams: Seams, into: Mutations, ?result: String): Void {
		final returns: String = resultOf(node, seams) ?? result ?? UNDECLARED;
		final first: Null<QueryNode> = node.children[0];
		if (first != null) {
			if (node.kind == seams.accessKind && seams.mutators.contains(node.name ?? '')) {
				mark(first, seams, into);
			} else if (seams.castKinds.contains(node.kind)) {
				mark(first, seams, into);
			} else if (seams.typedCastKinds.contains(node.kind)) {
				for (operand in node.children) mark(operand, seams, into);
			} else if (seams.writeKinds.contains(node.kind) && (first.kind == seams.accessKind || first.kind == seams.indexKind)) {
				final receiver: Null<QueryNode> = first.children[0];
				if (receiver != null) mark(receiver, seams, into);
			} else if (node.kind == seams.callKind) {
				markReflected(node, source, seams, into);
			}
			collectFlows(node, source, seams, into, returns);
		}
		for (storage in UnseenCode.handed(node, seams.shape)) {
			final receiver: Null<QueryNode> = storage.children[0];
			if (receiver != null) mark(receiver, seams, into);
		}
		for (child in node.children) collectMutations(child, source, seams, into, returns);
	}

	/** The slot a value handed to the parameter at `index` of what `callee` names is stored in. */
	public static function paramSlot(callee: String, index: Int): String {
		return '$callee($index)';
	}

	/** The slot a value assigned to a field `name` is stored in. */
	public static function fieldSlot(name: String): String {
		return '.$name';
	}

	/** The slot a value handed to the parameter `index` of the constructor of `type` is stored in, as a call of it names it. */
	public static function constructorCallee(type: String, seams: Seams): Null<String> {
		final ctor: Null<String> = seams.constructorName;
		return ctor == null ? null : '$type.$ctor';
	}

	/** A scope that has done nothing yet. */
	public static function noMutations(): Mutations {
		return {
			names: [],
			calls: [],
			flows: [],
			returns: [],
			called: [],
			callbacks: [],
			vetoed: [],
			assigned: []
		};
	}

	/** The slot a value initialising the local `decl` is stored in: one declaration, so no name another scope reuses. */
	public static function localSlot(decl: QueryNode): String {
		final span: Null<Span> = decl.span;
		return span == null ? '=' : '=${span.from}:${span.to}';
	}

	/** The slot a value the function `name` returns is stored in: its return type. */
	public static function returnSlot(name: String): String {
		return '$name()';
	}

	/** Record the name `node` changes an array through, its parentheses peeled: a name, a field, or a call's function. */
	private static function mark(node: QueryNode, seams: Seams, into: Mutations): Void {
		final target: QueryNode = peel(node, seams);
		final named: Null<QueryNode> = target.kind == seams.callKind ? target.children[0] : target;
		final name: Null<String> = named?.name;
		if (named == null || name == null || (named.kind != seams.identKind && named.kind != seams.accessKind)) return;
		if (target.kind == seams.callKind)
			into.calls[name] = true;
		else
			into.names[name] = true;
	}

	/** `Reflect.setField(o, 'items', v)` and every other reflective call naming a member by a literal key. */
	private static function markReflected(call: QueryNode, source: String, seams: Seams, into: Mutations): Void {
		final callee: Null<QueryNode> = call.children[0];
		if (callee == null || callee.kind != seams.accessKind) return;
		final receiver: Null<QueryNode> = callee.children[0];
		if (receiver == null || receiver.kind != seams.identKind) return;
		final at: Null<Int> = seams.reflectiveCalls['${receiver.name}.${callee.name}'];
		final key: Null<QueryNode> = at == null ? null : call.children[at + 1];
		final literal: Null<StringLiteral> = key == null ? null : seams.fold?.literalOf(key, source);
		if (literal != null) into.names[literal.content] = true;
	}

	/** The node under any parentheses around it. */
	private static function peel(node: QueryNode, seams: Seams): QueryNode {
		var target: QueryNode = node;
		while (target.kind == seams.parenKind && target.children.length == 1) target = target.children[0];
		return target;
	}

	/** The name `node` writes as a plain variable or a field path's last segment, else null. */
	private static function nameOfPath(node: QueryNode, seams: Seams): Null<String> {
		final target: QueryNode = peel(node, seams);
		return target.kind == seams.identKind || target.kind == seams.accessKind ? target.name : null;
	}

	/**
	 * Records the slots `node` hands a value to — a call or constructor argument, an assigned field, a field's or a local's
	 * initialiser, an object literal's field, the `returns` slot of a `return`, the unseen slot of an indexed write, of an
	 * array element or of what a lambda evaluates to — when the value is named by a variable or a field path, or is what a
	 * call returns.
	 */
	private static function collectFlows(node: QueryNode, source: String, seams: Seams, into: Mutations, returns: String): Void {
		final first: Null<QueryNode> = node.children[0];
		final name: Null<String> = node.name;
		final last: Null<QueryNode> = node.children[node.children.length - 1];
		if (first == null || last == null) return;
		if (node.kind == seams.callKind) {
			flowCall(node, first, source, seams, into);
		} else if (node.kind == seams.newKind) {
			final callee: Null<String> = name == null ? null : constructorCallee(name, seams);
			if (callee != null) flowArguments(callee, node.children.filter(c -> !seams.typeKinds.contains(c.kind)), source, seams, into);
		} else if (seams.writeKinds.contains(node.kind) && node.children.length == 2) {
			final field: Null<String> = nameOfPath(first, seams);
			if (field != null) into.assigned[field] = true;
			flowValue(last, field == null ? UNDECLARED : fieldSlot(field), seams, into);
		} else if (seams.fieldKinds.contains(node.kind) && name != null) {
			flowValue(last, fieldSlot(name), seams, into);
		} else if (seams.localKinds.contains(node.kind)) {
			flowValue(last, localSlot(node), seams, into);
		} else {
			collectResultFlows(node, last, seams, into, returns);
		}
	}

	/**
	 * Records where each of `args`, handed to what `callee` names, goes: a value into the parameter's slot, a lambda's
	 * parameters into the callback group of that position. Any other value in a position refuses the position's groups: the
	 * rule does not follow a callback it cannot read.
	 */
	private static function flowArguments(callee: String, args: Array<QueryNode>, source: String, seams: Seams, into: Mutations): Void {
		for (i => arg in args) {
			final slot: String = paramSlot(callee, i);
			final value: QueryNode = peel(arg, seams);
			if (seams.lambdaKinds.contains(value.kind)) {
				flowLambda(slot, value, source, seams, into);
			} else {
				flowValue(value, slot, seams, into);
				into.vetoed[slot] = true;
			}
		}
	}

	/**
	 * Records that the value `node` goes into `slot`: under the name it is read by, or under the function whose call it is.
	 * Either operand of a null coalescing and either branch of a conditional may be the value, so each is followed.
	 */
	private static function flowValue(node: QueryNode, slot: String, seams: Seams, into: Mutations): Void {
		final value: QueryNode = peel(node, seams);
		final first: Null<QueryNode> = value.children[0];
		if (value.kind == seams.coalesceKind || value.kind == seams.ternaryKind) {
			final operands: Array<QueryNode> = value.kind == seams.ternaryKind ? value.children.slice(1) : value.children;
			for (operand in operands) flowValue(operand, slot, seams, into);
			return;
		}
		final callee: Null<String> = value.kind == seams.callKind && first != null ? nameOfPath(first, seams) : null;
		final name: Null<String> = nameOfPath(value, seams);
		if (callee != null)
			into.returns.push(callee, slot);
		else if (name != null)
			into.flows.push(name, slot);
	}

	/**
	 * Records what the `lambda` handed to the argument `slot` does with each parameter: an annotated parameter or one its body
	 * changes an array through refuses its callback group, the slots its body hands it to join the group's.
	 */
	private static function flowLambda(slot: String, lambda: QueryNode, source: String, seams: Seams, into: Mutations): Void {
		final body: Null<QueryNode> = lambda.children[lambda.children.length - 1];
		final inner: Mutations = noMutations();
		if (body != null) collectMutations(body, source, seams, inner);
		final params: Array<QueryNode> = lambda.children.filter(c -> seams.paramKinds.contains(c.kind));
		for (i => param in params) {
			final group: String = paramSlot(slot, i);
			final name: Null<String> = param.name;
			final onward: Null<Array<String>> = name == null ? null : inner.flows[name];
			if (name == null || param.type != null || inner.names.exists(name))
				into.vetoed[group] = true;
			else if (onward != null)
				for (to in onward) into.callbacks.push(group, to);
		}
	}

	/** The slot a `return` directly in `node`'s body hands its value to: a named function's return type, a lambda's unseen result. */
	private static function resultOf(node: QueryNode, seams: Seams): Null<String> {
		final name: Null<String> = node.name;
		if (seams.lambdaKinds.contains(node.kind)) return UNDECLARED;
		return name != null && (seams.functionKinds.contains(node.kind) || seams.localFunctionKinds.contains(node.kind))
			? returnSlot(name) : null;
	}

	/**
	 * Records the slots a value `node` makes ends in, `last` its last child: what a `return` hands to `returns`, an object
	 * literal's field value, and the unseen slot of an array or map literal's element and of what a lambda evaluates to.
	 */
	private static function collectResultFlows(node: QueryNode, last: QueryNode, seams: Seams, into: Mutations, returns: String): Void {
		final name: Null<String> = node.name;
		if (seams.returnKinds.contains(node.kind)) {
			flowValue(last, returns, seams, into);
		} else if (node.kind == seams.objectFieldKind && name != null) {
			flowValue(last, fieldSlot(name), seams, into);
		} else if (node.kind == seams.arrayLiteralKind) {
			for (element in node.children) {
				final value: Null<QueryNode> = element.kind == seams.mapEntryKind ? element.children[element.children.length - 1] : element;
				if (value != null) flowValue(value, UNDECLARED, seams, into);
			}
		} else if (seams.lambdaKinds.contains(node.kind) && !seams.paramKinds.contains(last.kind)) {
			flowValue(last, UNDECLARED, seams, into);
		}
	}

	/**
	 * Records the call `call` of `callee`: its arguments go into what it calls by position. A partial application (`f.bind(a)`)
	 * fills the parameters of `f` the same way and hands `f` on as a value, since its result is called where the run cannot see.
	 */
	private static function flowCall(call: QueryNode, callee: QueryNode, source: String, seams: Seams, into: Mutations): Void {
		final target: QueryNode = peel(callee, seams);
		final receiver: Null<QueryNode> = target.kind == seams.accessKind && seams.bindMethods.contains(target.name ?? '')
			? target.children[0] : null;
		final bound: Null<String> = receiver == null ? null : nameOfPath(receiver, seams);
		if (bound != null) into.flows.push(bound, UNDECLARED);
		final name: Null<String> = bound ?? nameOfPath(callee, seams);
		if (name == null) return;
		if (bound == null) into.called[name] = true;
		flowArguments(name, call.children.slice(1), source, seams, into);
	}

}

/** The one answer to "which type name heads this written type, and where", for the array type and its read-only view. */
@:nullSafety(Strict) private final class TypeHeads {

	/** The span of `node`'s name where its source starts with it and the name is one of `names`. */
	public static function headAt(node: QueryNode, names: Array<String>, source: String): Null<Span> {
		final name: Null<String> = node.name;
		final span: Null<Span> = node.span;
		return name != null && span != null && (names.contains(name) && source.substr(span.from, name.length) == name)
			? new Span(span.from, span.from + name.length) : null;
	}

	/** The span of the name heading `type` when it is one of `names` over one element type, else null. */
	public static function typeHead(type: Null<QueryNode>, names: Array<String>, source: String, seams: Seams): Null<Span> {
		return type == null || !seams.typeKinds.contains(type.kind) || type.children.length != 1 ? null : headAt(type, names, source);
	}

	/** Whether `type` is the read-only array type itself, so a slot of it takes the view as it is. */
	public static function readOnlyTyped(type: QueryNode, seams: Seams): Bool {
		return seams.readOnlyNames.contains(type.name ?? '');
	}

}

/**
 * The one answer to "does a function hand its caller an array only the caller holds, and what does typing its return with
 * the array type rewrite": the ownership half of `PreferReadOnlyArray`, over the proof `MemberReach.freshReturns` gives. A
 * return that proof cannot follow counts as storage something keeps, so its function is judged by its callers alone.
 */
@:nullSafety(Strict) private final class ReturnOwnership {

	/**
	 * What the `return`s of `fn` hand out when nothing else holds any of it, or null when one of them hands out an array
	 * something may keep. A function returning `null` alone hands out no array, so it is none.
	 */
	public static function freshReturns(fn: QueryNode, ctx: FileCtx, seams: Seams): Null<Array<FreshReturn>> {
		final span: Null<Span> = fn.span;
		final fresh: Null<Array<FreshReturn>> = span == null ? null : ctx.reach().freshReturns(ctx.file, span);
		return fresh?.exists(r -> r.value.kind != seams.nullKind) == true ? fresh : null;
	}

	/**
	 * The heads to rewrite so that a function returning `fresh` is typed with the array: its return type `type`'s and that of
	 * each local it returns typed as the view. Null when one of them cannot be read, or when a value is a call of a function
	 * itself typed as the view: it waits until that function goes back to the array.
	 */
	public static function widenedHeads(type: QueryNode, fresh: Array<FreshReturn>, ctx: FileCtx, seams: Seams): Null<Array<Span>> {
		final own: Null<Span> = viewHead(type, ctx, seams);
		if (own == null) return null;
		final heads: Array<Span> = [own];
		for (handed in fresh) {
			final written: Null<QueryNode> = handed.local?.type;
			if (written != null && !TypeHeads.readOnlyTyped(written, seams)) continue;
			if (returnsView(handed.value, ctx, seams)) return null;
			if (written == null) continue;
			final head: Null<Span> = viewHead(written, ctx, seams);
			if (head == null) return null;
			final at: Span = head;
			if (!heads.exists(h -> h.from == at.from)) heads.push(at);
		}
		return heads;
	}

	/**
	 * The edits writing the array type back over every head of each of `plans` still reading as the view. The heads of one
	 * plan share a group, numbered from `firstGroup`: a return type and the local it returns compile only together.
	 */
	public static function widenings(plans: Array<Plan>, source: String, seams: Seams, firstGroup: Int): Array<GroupedEdit> {
		return [
			for (i => plan in plans)
				if (plan.heads.foreach(h -> seams.readOnlyNames.contains(source.substring(h.from, h.to))))
					for (head in plan.heads) { span: head, text: seams.arrayNames[0], group: firstGroup + i }
		];
	}

	/** The span of the read-only type's name heading `type`, where the file binds that name to it and to no type of its own. */
	private static function viewHead(type: QueryNode, ctx: FileCtx, seams: Seams): Null<Span> {
		final head: Null<Span> = TypeHeads.typeHead(type, seams.readOnlyNames, ctx.source, seams);
		final name: String = type.name ?? '';
		if (name == seams.readOnly) return head;
		final index: Null<SymbolIndex> = ctx.symbols();
		final info: Null<FileInfo> = index?.fileInfo(ctx.file);
		return index != null && info != null && index.typing.bareBinding(info, name, seams.readOnly) == BareBinding.Same ? head : null;
	}

	/** Whether `value` is a call of a function written as returning the read-only type. */
	private static function returnsView(value: QueryNode, ctx: FileCtx, seams: Seams): Bool {
		final written: Null<String> = ctx.reach().declaredReturnOf(ctx.file, value);
		return switch written == null ? null : seams.typeSyntax(written)?.shape {
			case Nominal(path, _): seams.readOnlyNames.contains(path);
			case _: false;
		};
	}

}

/**
 * The one answer to "which declarations typed with the built-in array type change nothing through it, so that they may be its
 * read-only view": a class field, a typedef field, a parameter, a return type or an annotated local of type `Array<T>` that no
 * code mutates through its name, and whose every sink the run proves takes the view, is flagged and retyped
 * `haxe.ds.ReadOnlyArray<T>`. `Severity.Info`, DEFAULT OFF, a `RiskyFix`: an edit the compiler oracle rejects is reverted.
 *
 * The read-only type is a VIEW, not a copy: an `Array<T>` holder may still change it, it is no snapshot, its elements mutate.
 * So a RETURN type follows ownership (`ReturnOwnership`): the array when every `return` hands over one nothing else holds.
 *
 * ## The syntactic pre-filter
 *
 * A declaration is no candidate when a mutating method of the array type is read off its name (`items.push`,
 * `this.items.sort`), when its name is the target of an index or field write (`items[0] = v`, `items.length = 0`), when it
 * is cast (`cast items`, `cast(items, T)`), or when a reflective call names it with a literal key. A return type is no
 * candidate when the same is done to a call of its function (`all().push(x)`). Fields and return types are judged against every file
 * of the project (the run's and the declared `resolutionRoots`), parameters and locals against the member function holding them.
 *
 * ## What is refused
 *
 * An `extern` type or member, one carrying `@:keep` or `@:rtti`, a declaration under `#if`, and a name occurring in
 * conditional code no declared build compiles (`ReachLiveness.collectUnverified`). The signature of a function that
 * overrides, is overridden by name, is abstract, or is a member of an interface of the run, since its siblings would have to
 * change with it, and every member of an interface; a property and its accessors, whose types the compiler matches. A
 * PUBLIC position — a public member of a type that is not private, any member of a class that is neither private nor final
 * (Haxe `private` is visible to subclasses, which may mutate the field or override the method with an `Array<T>`
 * parameter), a field of a typedef that is not private — has users the oracle only sees when a configured build compiles
 * every one of them: it is refused unless the rule's option `closedWorld` is `true`.
 *
 * ## Order and passes
 *
 * A finding is a chain the rule proves whole: a declaration whose array flows into a slot (an argument, an assigned or
 * initialised field or local, an object literal's field, a returned value's return type, a parameter of a callback) that the
 * run does not declare, declares with another type than the read-only one, or declares as an `Array<T>` it does not also
 * flag is dropped, repeating to a fixed point; a return type flows wherever a call of its function is handed. An array
 * element and what a lambda evaluates to are slots no declaration fills. The array parameters of the callbacks one parameter
 * position of one member name declares — the interface's and every implementation's — and the lambdas passed for them are
 * one chain, flagged whole or not at all. Under `closedWorld` a function nobody calls keeps its return type. The receiving
 * declarations are edited first, so a bisect keeping one half keeps the pair. The edits write the short name and the fix
 * adds its import, which shares one `GroupedFix` group with every edit needing it, so no bisect keeps an unused import.
 */
@:nullSafety(Strict)
final class PreferReadOnlyArray extends RuleBase implements RiskyFix implements GroupedFix implements DefaultOff implements ConfigAware
		implements OptionKeyed {

	private static inline final RULE_ID: String = 'prefer-read-only-array';

	/** The option declaring that every caller of a public member is compiled by a configured build. */
	private static final CLOSED_WORLD_KEY: String = 'closedWorld';

	/** The prefix of a key a declaration of another type than the array type fills its slot with: no finding ever has it. */
	private static final FIXED: String = '!';

	/** Each flagged declaration, by file and the span of its type, with the head its edit rewrites. */
	private final _plans: Map<String, Plan> = [];

	/** Every array-typed slot the run declares (a field, a parameter), by slot name, as the keys of its type span. */
	private final _slots: Map<String, Array<String>> = [];

	/** The slots each flagged declaration hands its array to, by the key of the declaration. */
	private final _flows: Map<String, Array<String>> = [];

	/**
	 * The keys of the array-typed parameters of the callbacks declared at one parameter position of one member name — in an
	 * interface and every implementation alike — by that position: retyped all together or not at all.
	 */
	private final _groups: Map<String, Array<String>> = [];

	/** The parameter position of each key `_groups` holds. */
	private final _groupOf: Map<String, String> = [];

	/** The linter's memoised per-file config resolver; null when run outside it (falls back to `LintConfig.discover`). */
	private var _resolveConfig: Null<(String) -> LintConfig> = null;

	public function new() {
		super(RULE_ID, 'an array declaration nothing mutates through — declared as the read-only view of the array', RuleCategory.Design);
	}

	public function setConfigResolver(resolve: Null<(String) -> LintConfig>): Void {
		_resolveConfig = resolve;
	}

	public function acceptedOptions(): Array<String> {
		return [CLOSED_WORLD_KEY];
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		_plans.clear();
		_slots.clear();
		_flows.clear();
		_groups.clear();
		_groupOf.clear();
		final seams: Null<Seams> = seamsOf(plugin);
		if (seams == null) return [];
		// what mutates an array, and what its declaration flows into, may sit in a file the run does not cover
		final project: Array<{ file: String, source: String }> = RefactorSupport.resolutionProjectSourcesOf(plugin) ?? files;
		return ofRun(judgeRun(CheckScan.parseAll(plugin, project), plugin, seams), files);
	}

	/** The edits recorded for each flagged declaration while its head still reads so, the receiving declarations first. */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return fixGrouped(source, violations, plugin, index).map(edit -> { span: edit.span, text: edit.text });
	}

	public function fixGrouped(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<GroupedEdit> {
		final first: Null<Violation> = violations[0];
		final seams: Null<Seams> = seamsOf(plugin);
		if (first == null || seams == null) return [];
		final printer: Null<TypeRefPrinter> = printerOf(source, first.file, plugin, index);
		final printed: Null<PrintedTypeRef> = printer?.print(seams.readOnly);
		final text: String = printed == null ? seams.readOnly : printed.text;
		final imports: Null<ImportGroups> = printer?.importGroups();
		// The import and every rewrite that needs it stand or fall together: a bisect keeping the import alone leaves it unused.
		final group: Null<Int> = imports == null || printed == null ? null : imports.groupOf(printed.importPath);
		final sinks: Array<GroupedEdit> = [];
		final sources: Array<GroupedEdit> = [];
		final widened: Array<Plan> = [];
		for (v in violations) {
			final at: Null<Span> = v.span;
			final plan: Null<Plan> = at == null || v.declineReason != null ? null : _plans[CheckScan.spanKey(v.file, at)];
			if (plan == null) continue;
			if (plan.widens)
				widened.push(plan);
			else
				for (head in plan.heads) if (seams.arrayNames.contains(source.substring(head.from, head.to)))
					(plan.sink ? sinks : sources).push({ span: head, text: text, group: group });
		}
		final ordered: Array<GroupedEdit> = sinks.concat(sources);
		final narrowing: Array<GroupedEdit> = imports == null || ordered.length == 0 ? ordered : ordered.concat(imports.edits);
		return narrowing.concat(ReturnOwnership.widenings(widened, source, seams, imports?.edits.length ?? 0));
	}

	/** Read what the whole run mutates and shares, then judge the declarations of each file against it. */
	private function judgeRun(
		parsed: Array<{ file: String, source: String, tree: QueryNode }>, plugin: GrammarPlugin, seams: Seams
	): Array<Violation> {
		final facts: RunFacts = { mutated: ArrayFlows.noMutations(), contracts: [], unverified: [] };
		final live: () -> Null<ReachLiveness> = ReachLiveness.ofRun(plugin);
		for (item in parsed) {
			ArrayFlows.collectMutations(item.tree, item.source, seams, facts.mutated);
			collectContracts(item.tree, seams, facts.contracts);
			declareSlots(item.tree, item.file, item.source, seams);
			ReachLiveness.collectUnverified(item.tree, item, false, seams.conditionalKinds, live, facts.unverified);
		}
		final symbols: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex(parsed, plugin);
		final out: Array<Violation> = [];
		for (item in parsed) {
			final ctx: FileCtx = {
				file: item.file,
				source: item.source,
				closedWorld: LintConfig.resolveWith(_resolveConfig, item.file).boolOption(RULE_ID, CLOSED_WORLD_KEY) == true,
				facts: facts,
				reach: MemberReach.onDemand(plugin, item.file, item.source),
				symbols: symbols
			};
			for (decl in item.tree.children) judgeType(decl, item.tree, ctx, seams, out);
		}
		dropBlocked(out);
		return out;
	}

	/** Judge the declarations of the module-level type `decl`, a child of `root`. */
	private function judgeType(decl: QueryNode, root: QueryNode, ctx: FileCtx, seams: Seams, out: Array<Violation>): Void {
		final lead: Array<QueryNode> = MemberKinds.precedingModifiers(decl, root, seams.leadKinds);
		if (pinned(lead, seams)) return;
		final open: Bool = !lead.exists(m -> m.kind == seams.privateKind);
		final cls: Null<QueryNode> = classOf(decl, seams);
		if (cls != null) {
			final sealed: Bool = cls != decl || lead.exists(m -> seams.sealingMetaNames.contains(m.name ?? ''));
			judgeClass(cls, open, sealed, ctx, seams, out);
		} else if (decl.kind == seams.aliasKind) {
			judgeTypedef(decl, open, ctx, seams, out);
		} else if (seams.interfaceKinds.contains(decl.kind)) {
			judgeInterface(decl, open, ctx, seams, out);
		}
	}

	/**
	 * Judge the members of the class `cls`. A member is exposed when the type is not private and the member is public or,
	 * the class not being `sealed` (final), a subclass outside the run may reach it: Haxe `private` is visible to subclasses.
	 */
	private function judgeClass(cls: QueryNode, open: Bool, sealed: Bool, ctx: FileCtx, seams: Seams, out: Array<Violation>): Void {
		final run: Mutations = ctx.facts.mutated;
		for (member in cls.children) {
			final name: Null<String> = member.name;
			final field: Bool = seams.fieldKinds.contains(member.kind);
			if (name == null || !(field || seams.functionKinds.contains(member.kind))) continue;
			final lead: Array<QueryNode> = MemberKinds.precedingModifiers(member, cls, seams.leadKinds);
			if (pinned(lead, seams)) continue;
			final exposed: Bool = open && (!sealed || lead.exists(m -> m.kind == seams.publicKind));
			final contract: Bool = ctx.facts.contracts.exists(name) || lead.exists(m -> m.kind == seams.overrideKind);
			final found: Array<Violation> = [];
			if (field) {
				if (!contract && !refused(name, run.names, exposed, ctx))
					flagType(member.type, 'field', name, false, run.flows[name], ctx, seams, found);
				keepNarrowing(found, name, seams, out);
				continue;
			}
			final scope: Mutations = ArrayFlows.noMutations();
			ArrayFlows.collectMutations(member, ctx.source, seams, scope);
			if (!contract) signature(member, name, exposed, run, scope, ctx, seams, found);
			callbacks(member, exposed, scope, ctx, seams, found);
			keepNarrowing(found, name, seams, out);
			for (child in member.children) locals(child, scope, ctx, seams, out);
		}
	}

	/**
	 * Judge the parameters of the function `fn` named `name` against `scope`, and its return type against what `results` calls
	 * and where it hands what the calls return.
	 */
	private function signature(
		fn: QueryNode, name: String, exposed: Bool, results: Mutations, scope: Mutations, ctx: FileCtx, seams: Seams, out: Array<Violation>
	): Void {
		// A function handed on as a value unifies its whole type with the slot it fills, which no finding retypes.
		if (results.flows.exists(name)) return;
		// A dynamic method a function is assigned to shares its whole type with every function assigned to it.
		if (results.assigned.exists(name)) return;
		var returned: Bool = false;
		for (child in fn.children) {
			final param: Null<String> = child.name;
			if (seams.paramKinds.contains(child.kind) && param != null) {
				if (!refused(param, scope.names, exposed, ctx))
					flagType(child.type, 'parameter', param, true, scope.flows[param], ctx, seams, out);
			} else if (!returned && seams.typeKinds.contains(child.kind)) {
				returned = true;
				if (!refused(name, results.calls, exposed, ctx) && !unseen(name, exposed, ctx))
					judgeReturn(fn, child, name, results.returns[name], ctx, seams, out);
			}
		}
	}

	/** Judge the annotated locals and the local functions under `node`, a part of a member function whose mutations are `scope`. */
	private function locals(node: QueryNode, scope: Mutations, ctx: FileCtx, seams: Seams, out: Array<Violation>): Void {
		final name: Null<String> = node.name;
		if (name != null && seams.localKinds.contains(node.kind) && !refused(name, scope.names, false, ctx))
			flagType(node.type, 'local', name, false, scope.flows[name], ctx, seams, out);
		if (name != null && seams.localFunctionKinds.contains(node.kind)) signature(node, name, false, scope, scope, ctx, seams, out);
		for (child in node.children) locals(child, scope, ctx, seams, out);
	}

	private function judgeTypedef(decl: QueryNode, open: Bool, ctx: FileCtx, seams: Seams, out: Array<Violation>): Void {
		final anon: Null<QueryNode> = decl.children[0];
		if (anon == null || decl.children.length != 1 || anon.kind != seams.anonKind) return;
		for (field in anon.children) {
			final name: Null<String> = field.name;
			final span: Null<Span> = field.span;
			if (name == null || span == null || refused(name, ctx.facts.mutated.names, open, ctx)) continue;
			final head: Null<Span> = typedefFieldHead(field, ctx.source, seams);
			if (head == null) continue;
			final found: Array<Violation> = [];
			report(span, head, 'typedef field', name, false, ctx.facts.mutated.flows[name], ctx, seams, found);
			keepNarrowing(found, name, seams, out);
		}
	}

	/** Flag the declaration typed `type`, handing its array to `slots`, when that type is the array type over one element type. */
	private function flagType(
		type: Null<QueryNode>, what: String, name: String, sink: Bool, slots: Null<Array<String>>, ctx: FileCtx, seams: Seams,
		out: Array<Violation>
	): Void {
		final head: Null<Span> = arrayHead(type, ctx.source, seams);
		final span: Null<Span> = type?.span;
		if (head != null && span != null) report(span, head, what, name, sink, slots, ctx, seams, out);
	}

	private function report(
		at: Span, head: Span, what: String, name: String, sink: Bool, slots: Null<Array<String>>, ctx: FileCtx, seams: Seams,
		out: Array<Violation>
	): Void {
		if (slots != null) _flows[CheckScan.spanKey(ctx.file, at)] = slots;
		flag(
			at, { heads: [head], sink: sink, widens: false },
			'\'$name\' ($what): nothing mutates the array through it — declare it ${seams.readOnly}, a read-only VIEW and not '
			+ 'a copy: whoever holds the array may still change it, it is no snapshot between threads, and its elements stay mutable',
			ctx, out
		);
	}

	/** Record the finding at `at` with the edit `plan` its fix makes. */
	private function flag(at: Span, plan: Plan, message: String, ctx: FileCtx, out: Array<Violation>): Void {
		_plans[CheckScan.spanKey(ctx.file, at)] = plan;
		out.push({
			file: ctx.file,
			span: at,
			rule: RULE_ID,
			severity: Severity.Info,
			message: message
		});
	}

	/**
	 * Judge the return type `type` of the function `fn` named `name`, whose calls hand their array to `slots`, by where the
	 * array comes from. One handing out storage something may keep is flagged when it is the array type, like any other
	 * declaration. One whose every `return` hands over an array nothing else holds is the caller's: the array type stays, and
	 * the read-only type goes back to it — unless a call's array lands where its type is inferred (an array element, what a
	 * lambda evaluates to), which may be typed by the view.
	 */
	private function judgeReturn(
		fn: QueryNode, type: QueryNode, name: String, slots: Null<Array<String>>, ctx: FileCtx, seams: Seams, out: Array<Violation>
	): Void {
		final span: Null<Span> = type.span;
		if (span == null || (!TypeHeads.readOnlyTyped(type, seams) && arrayHead(type, ctx.source, seams) == null)) return;
		final fresh: Null<Array<FreshReturn>> = ReturnOwnership.freshReturns(fn, ctx, seams);
		if (fresh == null) {
			flagType(type, 'return type', name, true, slots, ctx, seams, out);
			return;
		}
		final heads: Null<Array<Span>> = slots?.contains(ArrayFlows.UNDECLARED) == true
			? null : ReturnOwnership.widenedHeads(type, fresh, ctx, seams);
		if (heads == null) return;
		final rewritten: Array<Span> = heads;
		// the slot is an array again, so nothing typed as the view may be handed to it
		_slots.push(ArrayFlows.returnSlot(name), FIXED + CheckScan.spanKey(ctx.file, span));
		flag(
			span, { heads: rewritten, sink: true, widens: true },
			'\'$name\' (return type): every return hands over an array nothing else holds — declare it ${seams.arrayNames[0]}: '
			+ 'the caller owns it, and ${seams.readOnly} says somebody else does',
			ctx, out
		);
	}

	/** Records the array-typed slots the types of `tree` declare, whether or not the rule can retype them. */
	private function declareSlots(tree: QueryNode, file: String, source: String, seams: Seams): Void {
		for (decl in tree.children) {
			final owner: Null<QueryNode> = seams.interfaceKinds.contains(decl.kind) ? decl : classOf(decl, seams);
			final anon: Null<QueryNode> = decl.children[0];
			if (owner != null)
				for (member in owner.children) declareMember(member, owner.name, file, source, seams);
			else if (anon != null && decl.kind == seams.aliasKind && decl.children.length == 1 && anon.kind == seams.anonKind)
				for (field in anon.children) {
					final name: Null<String> = field.name;
					final span: Null<Span> = field.span;
					if (name != null && span != null)
						_slots.push(
							ArrayFlows.fieldSlot(name),
							(typedefFieldHead(field, source, seams) == null ? FIXED : '') + CheckScan.spanKey(file, span)
						);
				}
		}
	}

	/**
	 * Records the array slots `member` declares: a field, a parameter, an annotated local of its body, and a parameter of a
	 * function-typed field or parameter — the slot a call of that callback hands its array to. The callback parameters of one
	 * position of one member name are one group, whichever type of the run declares them.
	 */
	private function declareMember(member: QueryNode, owner: Null<String>, file: String, source: String, seams: Seams): Void {
		final name: Null<String> = member.name;
		if (name == null) return;
		if (seams.fieldKinds.contains(member.kind)) {
			declareTyped(ArrayFlows.fieldSlot(name), member.type, file, source, seams);
			for (inner in callbackParams(member.type, source, seams))
				_slots.push(ArrayFlows.paramSlot(name, inner.index), CheckScan.spanKey(file, inner.at));
		} else if (seams.functionKinds.contains(member.kind)) {
			final callee: Null<String> = name == seams.constructorName
				? (owner == null ? null : ArrayFlows.constructorCallee(owner, seams))
				: name;
			if (callee == null) return;
			declareTyped(ArrayFlows.returnSlot(callee), returnTypeOf(member, seams), file, source, seams);
			final params: Array<QueryNode> = member.children.filter(c -> seams.paramKinds.contains(c.kind));
			for (i => param in params) {
				declareTyped(ArrayFlows.paramSlot(callee, i), param.type, file, source, seams);
				for (inner in callbackParams(param.type, source, seams)) {
					final key: String = CheckScan.spanKey(file, inner.at);
					final group: String = ArrayFlows.paramSlot(callee, i);
					_slots.push(ArrayFlows.paramSlot(param.name ?? '', inner.index), key);
					_groups.push(group, key);
					_groupOf[key] = group;
				}
			}
			for (child in member.children) declareLocals(child, file, source, seams);
		}
	}

	/**
	 * Records that `type` fills `slot`: an array type with the key of its finding, the read-only type as taking the view, any
	 * other type with a key no finding has. An untyped declaration records nothing, so a flow into it is never proved.
	 */
	private function declareTyped(slot: String, type: Null<QueryNode>, file: String, source: String, seams: Seams): Void {
		final span: Null<Span> = type?.span;
		if (type == null || span == null) return;
		final key: String = CheckScan.spanKey(file, span);
		if (arrayHead(type, source, seams) != null)
			_slots.push(slot, key);
		else if (TypeHeads.readOnlyTyped(type, seams))
			_slots[slot] = _slots[slot] ?? [];
		else
			_slots.push(slot, FIXED + key);
	}

	/**
	 * Drops each finding whose array flows into a slot it cannot prove takes the read-only view: one the run does not declare
	 * (a library's, an untyped one, an array element), one declared with another type, or an array slot the run does not
	 * also flag. A callback parameter goes with every other of its group, since a function type unifies only with one of the
	 * same parameter types. Dropping one finding can free another's slot, so it repeats until none changes.
	 */
	private function dropBlocked(out: Array<Violation>): Void {
		var changed: Bool = true;
		while (changed) {
			changed = false;
			for (v in out.copy()) {
				final span: Null<Span> = v.span;
				final key: Null<String> = span == null ? null : CheckScan.spanKey(v.file, span);
				if (key == null || !flowBlocked(key)) continue;
				out.remove(v);
				_plans.remove(key);
				changed = true;
			}
		}
	}

	private function blocked(slot: String): Bool {
		final keys: Null<Array<String>> = _slots[slot];
		return keys == null || keys.exists(key -> !_plans.exists(key));
	}

	/** Whether the finding at `key` must go: its array flows into a slot left an array, or its callback group lost a member. */
	private function flowBlocked(key: String): Bool {
		final slots: Null<Array<String>> = _flows[key];
		if (slots != null && slots.exists(blocked)) return true;
		final group: Null<String> = _groupOf[key];
		final members: Null<Array<String>> = group == null ? null : _groups[group];
		return members != null && members.exists(k -> !_plans.exists(k));
	}

	/** Judge the callback parameters of the functions the interface `decl` declares: every member of it is as public as the type. */
	private function judgeInterface(decl: QueryNode, open: Bool, ctx: FileCtx, seams: Seams, out: Array<Violation>): Void {
		for (member in decl.children) if (
			seams.functionKinds.contains(member.kind) && !pinned(MemberKinds.precedingModifiers(member, decl, seams.leadKinds), seams)
		) {
			final scope: Mutations = ArrayFlows.noMutations();
			ArrayFlows.collectMutations(member, ctx.source, seams, scope);
			final found: Array<Violation> = [];
			callbacks(member, open, scope, ctx, seams, found);
			keepNarrowing(found, member.name, seams, out);
		}
	}

	/**
	 * Flag each parameter of a function-typed parameter of `fn` that is the array type. Its group stands or falls whole, so a
	 * parameter is left unflagged when a call fills its position with something other than a lambda or with a lambda that
	 * changes or annotates the parameter, when the function hands the callback on (a flow of its name), or when the parameter
	 * is refused; a lambda passed for it adds the slots its parameter's array goes on to.
	 */
	private function callbacks(fn: QueryNode, exposed: Bool, scope: Mutations, ctx: FileCtx, seams: Seams, out: Array<Violation>): Void {
		final run: Mutations = ctx.facts.mutated;
		final own: Null<String> = fn.name;
		// A function handed on as a value, or assigned one, unifies its callback types with a slot no finding retypes.
		if (own != null && (run.flows.exists(own) || run.assigned.exists(own))) return;
		for (param in fn.children) {
			final name: Null<String> = param.name;
			if (
				name == null
				|| !seams.paramKinds.contains(param.kind)
				|| refused(name, scope.names, exposed, ctx)
				|| scope.flows.exists(name)
			)
				continue;
			for (inner in callbackParams(param.type, ctx.source, seams)) {
				final position: Null<String> = _groupOf[CheckScan.spanKey(ctx.file, inner.at)];
				final group: Null<String> = position == null ? null : ArrayFlows.paramSlot(position, inner.index);
				if (position != null && group != null && !run.vetoed.exists(position) && !run.vetoed.exists(group))
					report(inner.at, inner.head, 'callback parameter', inner.name ?? name, true, run.callbacks[group], ctx, seams, out);
			}
		}
	}

	/**
	 * Records the slot of each annotated local under `node` typed with the array type, and the slot a call of a local typed
	 * as a function hands each array parameter.
	 */
	private function declareLocals(node: QueryNode, file: String, source: String, seams: Seams): Void {
		final name: Null<String> = node.name;
		if (seams.localKinds.contains(node.kind)) {
			declareTyped(ArrayFlows.localSlot(node), node.type, file, source, seams);
			for (inner in callbackParams(node.type, source, seams))
				_slots.push(ArrayFlows.paramSlot(name ?? '', inner.index), CheckScan.spanKey(file, inner.at));
		} else if (name != null && seams.localFunctionKinds.contains(node.kind)) {
			declareTyped(ArrayFlows.returnSlot(name), returnTypeOf(node, seams), file, source, seams);
			final params: Array<QueryNode> = node.children.filter(c -> seams.paramKinds.contains(c.kind));
			for (i => param in params) declareTyped(ArrayFlows.paramSlot(name, i), param.type, file, source, seams);
		}
		for (child in node.children) declareLocals(child, file, source, seams);
	}

	/**
	 * The findings among `found` on the files of the run. One whose array goes on into a declaration outside them is reported and
	 * not fixed: the driver writes only the run's files, and the two are retyped together or not at all.
	 */
	private function ofRun(found: Array<Violation>, files: Array<{ file: String, source: String }>): Array<Violation> {
		final inRun: Map<String, Bool> = [ for (entry in files) entry.file => true ];
		final outside: Map<String, String> = [
			for (v in found) if (v.span != null && !inRun.exists(v.file)) CheckScan.spanKey(v.file, v.span) => v.file
		];
		final out: Array<Violation> = found.filter(v -> inRun.exists(v.file));
		for (v in out) {
			final span: Null<Span> = v.span;
			final beyond: Null<String> = span == null ? null : chainFrom(CheckScan.spanKey(v.file, span)).find(outside.exists);
			if (beyond != null)
				v.declineReason = 'its array goes on into a declaration in ${outside[beyond]}, which this run does not cover';
		}
		return out;
	}

	/**
	 * The keys of the findings that must be retyped with the one at `key`: those its array flows into and its callback group, at any
	 * depth.
	 */
	private function chainFrom(key: String): Array<String> {
		final chain: Array<String> = [key];
		// the loop reads what it appends, so the chain is followed to its end
		for (at in chain) {
			final slots: Null<Array<String>> = _flows[at];
			if (slots != null) for (slot in slots) chain.pushAllUnique(_slots[slot] ?? []);
			final group: Null<String> = _groupOf[at];
			if (group != null) chain.pushAllUnique(_groups[group] ?? []);
		}
		return chain;
	}

	/** The span of the array type's name heading `type`, or null when `type` is not the array type over one element type. */
	private static inline function arrayHead(type: Null<QueryNode>, source: String, seams: Seams): Null<Span> {
		return TypeHeads.typeHead(type, seams.arrayNames, source, seams);
	}

	/**
	 * Whether the declaration `name` must stay as written: `mutated` changes it,
	 * conditional code no build compiles names it, or it is public in an open world.
	 */
	private static function refused(name: String, mutated: Map<String, Bool>, exposed: Bool, ctx: FileCtx): Bool {
		return mutated.exists(name) || ctx.facts.unverified.exists(name) || (exposed && !ctx.closedWorld);
	}

	/** Whether a declaration led by `lead` is extern, or kept or described by name for reflection. */
	private static function pinned(lead: Array<QueryNode>, seams: Seams): Bool {
		return lead.exists(m -> m.kind == seams.externKind || seams.pinningMetaNames.contains(m.name ?? ''));
	}

	/** The head of a short structure field, whose type projects as a flat run of references: only `Array<E>` with a nominal `E`. */
	private static function shortHead(field: QueryNode, source: String, seams: Seams): Null<Span> {
		final refs: Array<QueryNode> = field.children.filter(c -> seams.typeRefKinds.contains(c.kind));
		return refs.length == 2 ? TypeHeads.headAt(refs[0], seams.arrayNames, source) : null;
	}

	/**
	 * The printer that spells the read-only type for this file: it decides the short name, the import that brings it in, or the
	 * full path where the short name is bound to something else.
	 */
	private static function printerOf(source: String, file: String, plugin: GrammarPlugin, index: Null<SymbolIndex>): Null<TypeRefPrinter> {
		final root: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
		if (root == null) return null;
		final provider: Null<TypeInfoProvider> = RunScan.typeInfoOf(plugin);
		return TypeRefPrinter.forFile(file, source, root, provider == null ? [] : provider.importMap(source, file), plugin, index);
	}

	/**
	 * Record every member name of an interface of `root`, and of a class member that overrides or has no body (an abstract
	 * one): a signature its siblings share. A property accessor shares its type with its property, so both names are recorded.
	 */
	private static function collectContracts(root: QueryNode, seams: Seams, into: Map<String, Bool>): Void {
		for (child in root.children) {
			final iface: Bool = seams.interfaceKinds.contains(child.kind);
			final decl: Null<QueryNode> = iface ? child : classOf(child, seams);
			if (decl == null) continue;
			for (member in decl.children) {
				final name: Null<String> = member.name;
				if (name == null || !(seams.fieldKinds.contains(member.kind) || seams.functionKinds.contains(member.kind))) continue;
				if (
					iface
					|| member.children.exists(c -> c.kind == seams.noBodyKind)
					|| MemberKinds.precedingModifiers(member, decl, seams.leadKinds).exists(m -> m.kind == seams.overrideKind)
				)
					into[name] = true;
				for (prefix in seams.accessorPrefixes) if (name.startsWith(prefix)) {
					into[name] = true;
					into[name.substr(prefix.length)] = true;
				}
			}
		}
	}

	private static function seamsOf(plugin: GrammarPlugin): Null<Seams> {
		final shape: RefShape = plugin.refShape();
		final readOnly: Null<String> = shape.execution?.readOnlyArrayType;
		final access: Null<String> = shape.fieldAccessKind;
		final call: Null<String> = shape.callKind;
		final arrays: Array<String> = kindsOf(shape.arrayTypeNames);
		if (readOnly == null || access == null || call == null || arrays.length == 0) return null;
		final localFunctions: Array<String> = kindsOf(shape.localFunctionKinds);
		final rest: Null<String> = shape.restParamKind;
		return {
			arrayNames: arrays,
			readOnly: readOnly,
			readOnlyNames: [readOnly, SourceText.lastSegment(readOnly)],
			mutators: kindsOf(shape.execution?.mutatingArrayMethods),
			classKinds: kindsOf(shape.classDeclKinds),
			finalClassKind: shape.finalClassDeclKind,
			containerKinds: kindsOf(shape.visibilityContainerKinds),
			sealingMetaNames: MemberKinds.withSetKinds([], [shape.finalClassMetaName]),
			interfaceKinds: kindsOf(shape.interfaceDeclKinds),
			aliasKind: shape.typeAliasDeclKind,
			anonKind: shape.anonTypeKind,
			fieldKinds: kindsOf(shape.fieldDeclKinds),
			functionKinds: kindsOf(shape.functionKinds).filter(k -> !localFunctions.contains(k)),
			localFunctionKinds: localFunctions,
			paramKinds: kindsOf(shape.paramKinds).filter(k -> k != rest),
			localKinds: kindsOf(shape.localDeclKinds),
			typeKinds: kindsOf(shape.typeAnnotationKinds),
			shortFieldKinds: kindsOf(shape.plainStructureFieldKinds),
			longFieldKinds: MemberKinds.withSetKinds([], [shape.structureVarFieldKind, shape.structureFinalFieldKind]),
			typeRefKinds: kindsOf(shape.typeRefChildKinds),
			leadKinds: kindsOf(shape.visibilityModifierKinds).concat(kindsOf(shape.modifierKinds)).concat(plugin.metaShape().metaKinds),
			publicKind: shape.publicModifierKind,
			privateKind: shape.privateModifierKind,
			overrideKind: shape.overrideModifierKind,
			externKind: shape.externModifierKind,
			pinningMetaNames: MemberKinds.withSetKinds([], [shape.retainedDeclMetaName, shape.reflectedDeclMetaName]),
			conditionalKinds: MemberKinds.withSetKinds(kindsOf(shape.conditionalRegionKinds), [shape.conditionalMemberKind]),
			shape: shape,
			writeKinds: shape.writeParentKinds,
			accessKind: access,
			indexKind: shape.indexAccessKind,
			callKind: call,
			newKind: shape.newExprKind,
			constructorName: shape.constructorName,
			identKind: shape.identKind,
			parenKind: shape.parenKind,
			castKinds: MemberKinds.withSetKinds([], [shape.uncheckedCastKind, shape.checkedCastKind]),
			reflectiveCalls: shape.execution?.reflectiveNameCalls ?? [],
			fold: plugin.stringFoldSupport(),
			lambdaKinds: kindsOf(shape.lambdaKinds),
			coalesceKind: shape.nullCoalesceKind,
			ternaryKind: shape.ternaryKind,
			returnKinds: MemberKinds.withSetKinds([], [shape.returnStatementKind, shape.returnExpressionKind]),
			typedCastKinds: kindsOf(shape.typedCastKinds),
			arrayLiteralKind: shape.arrayLiteralKind,
			nullKind: shape.nullLiteralKind,
			mapEntryKind: shape.mapLiteralEntryKind,
			objectFieldKind: shape.objectFieldKind,
			noBodyKind: shape.noBodyKind,
			accessorPrefixes: kindsOf(shape.accessorMethodPrefixes),
			bindMethods: kindsOf(shape.execution?.partialApplicationMethods),
			typeSyntax: plugin.typeSyntax
		};
	}

	/** The names an optional grammar list holds, none when the grammar leaves it unset. */
	private static function kindsOf(kinds: Null<Array<String>>): Array<String> {
		return kinds ?? [];
	}

	/**
	 * The node holding the members of the module-level declaration `decl`
	 * when it is a class: itself, or the form a `final` class wraps.
	 */
	private static function classOf(decl: QueryNode, seams: Seams): Null<QueryNode> {
		if (seams.classKinds.contains(decl.kind)) return decl;
		return decl.kind == seams.finalClassKind ? decl.children.find(c -> seams.containerKinds.contains(c.kind)) : null;
	}

	/** The head of a typedef field's array type, in its short form `name:Array<T>` or its `var` / `final` form. */
	private static function typedefFieldHead(field: QueryNode, source: String, seams: Seams): Null<Span> {
		return if (seams.shortFieldKinds.contains(field.kind))
			shortHead(field, source, seams)
		else if (seams.longFieldKinds.contains(field.kind))
			arrayHead(field.children[0]?.type, source, seams)
		else
			null;
	}

	/**
	 * Whether the return type of `name` goes unflagged because no code of the run calls it: a closed world sees every caller, so
	 * a function nobody calls is reached by something the run does not show (a reflective or macro-built runner).
	 */
	private static function unseen(name: String, exposed: Bool, ctx: FileCtx): Bool {
		return exposed && ctx.closedWorld && !ctx.facts.mutated.called.exists(name);
	}

	/**
	 * The parameters of the function type `type` that are the array type over one element type, read by the grammar's type
	 * syntax: the query tree does not project a function type's parameter types.
	 */
	private static function callbackParams(type: Null<QueryNode>, source: String, seams: Seams): Array<CallbackParam> {
		final span: Null<Span> = type?.span;
		final read: Null<TypeSyntax> = span == null ? null : seams.typeSyntax(source.substring(span.from, span.to));
		if (span == null || read == null) return [];
		return switch read.shape {
			case Function(params, _, _): [
				for (i => param in params)
					switch param.type.shape {
						case Nominal(path, [_]) if (seams.arrayNames.contains(path)):
							final from: Int = span.from + param.type.span.from;
							if (source.substr(from, path.length) == path)
								{
									index: i,
									name: param.name,
									at: new Span(from, span.from + param.type.span.to),
									head: new Span(from, from + path.length)
								};
							else
								continue;
						case _: continue;
					}
			];
			case _: [];
		};
	}

	/** The return type `fn` is written with: its first type child, the parameters' types being theirs. */
	private static function returnTypeOf(fn: QueryNode, seams: Seams): Null<QueryNode> {
		return fn.children.find(c -> seams.typeKinds.contains(c.kind));
	}

	/**
	 * Moves `found`, the findings on the declaration of the member `name`, to `out`, each with the name a file outside the run
	 * would spell to change the array through it or to override its signature. A constructor is overridden by nothing.
	 */
	private static function keepNarrowing(found: Array<Violation>, name: Null<String>, seams: Seams, out: Array<Violation>): Void {
		for (v in found) {
			if (name != null && name != seams.constructorName) v.narrows = [name];
			out.push(v);
		}
	}

}
