package anyparse.check.common.design;

import anyparse.check.scan.CheckScan;
import anyparse.check.scan.PurityScan;
import anyparse.ds.Set;
import anyparse.query.BranchPaths;
import anyparse.query.CallGraph;
import anyparse.query.CallGraphNames;
import anyparse.query.Constructs;
import anyparse.query.MemberKinds;
import anyparse.query.ModuleScan;
import anyparse.query.ShapeVocab;
import anyparse.query.SourceText;
import anyparse.query.SpanTypeInfoProvider;
import anyparse.query.SymbolIndex;
import anyparse.query.TreePath;
import anyparse.query.TypeSyntax;
import haxe.ds.Either;

using anyparse.util.Groups;
using anyparse.util.Strings;

/** The grammar kinds the rule reads and the builder its fix asks, resolved once per run. */
typedef CallbackSeams = {

	final plugin: GrammarPlugin;
	final shape: RefShape;
	final build: Constructs;
	final call: Null<String>;
	final ident: String;
	final access: Null<String>;
	final assign: Null<String>;
	final writes: Array<String>;
	final lambdas: Array<String>;
	final nested: Array<String>;
	final objectLiteral: Null<String>;
	final objectField: Null<String>;
	final expressionBodies: Array<String>;
	final blocks: Array<String>;
	final blockBody: Null<String>;
	final statement: Null<String>;
	final locals: Array<String>;
	final mutableLocals: Array<String>;
	final functions: Array<String>;
	final params: Array<String>;
	final types: Array<String>;
	final loops: Array<String>;
	final ifs: Array<String>;
	final tries: Array<String>;

	/** The conditionals whose branches `BranchPaths` tells apart. */
	final conditionals: Array<String>;

	/** The kinds of a value that names nothing: literals and the pure operators, no identifier. */
	final inert: Array<String>;

	final equality: Array<String>;
	final nullLiteral: Null<String>;
	final returnValue: Null<String>;
	final voidName: Null<String>;
	final containers: Array<String>;
	final alias: Null<String>;
	final anon: Null<String>;
	final fields: Array<String>;
	final leads: Array<String>;
	final staticKind: Null<String>;
	final privateKind: Null<String>;
	final upperInitial: Bool;

};

/** One file of the project as the call graph holds it. */
typedef ParsedUnit = { final file: String; final source: String; final tree: QueryNode; };

/**
 * A function of the project a call names: its graph node, the type declaring it, its declaration, whether it is
 * static, and whether its callers are knowable by name.
 */
typedef Callee = {
	final id: String;
	final unit: ParsedUnit;
	final owner: QueryNode;
	final ownerName: String;
	final fn: QueryNode;
	final name: String;
	final shared: Bool;
	final known: Bool;
};

/** The one call of a callback the callee makes, and the null tests of it. */
typedef CallbackCall = { final call: QueryNode; final tests: Array<QueryNode>; };

/** Every call of a callee the graph resolves, and each place a caller the census cannot see may hide. */
typedef CallCensus = { final sites: Array<CallSite>; final unknown: Array<String>; };

/** A call naming a callee, where it is written. */
typedef CallSite = { final unit: ParsedUnit; final call: QueryNode; final callee: Callee; };

/** Where a call passes a callback: the argument at `index`, or the field `slot` of the structure there when `field`. */
typedef CallbackSlot = { final slot: String; final index: Int; final field: Bool; };

/**
 * A callback a call passes that only stores its parameter into a local the calling function reads after the call, or
 * hands it (each element of it, when it loops over it) to a method of a local of the calling function (`pushed`).
 */
typedef StoringSetter = {
	final slot: CallbackSlot;
	final element: QueryNode;
	final holder: QueryNode;
	final local: String;
	final decl: QueryNode;
	final reads: Array<QueryNode>;
	final clean: Bool;
	final pushed: Null<Accumulation>;
};

/**
 * What a callback handing its parameter to a method of the local `local` runs: its body, the read of the parameter in it,
 * and the call it makes per element when its body loops over the parameter (`each`). A method reference of the local is its
 * own body and reads no parameter (`use` null): the value is handed to it as its one argument.
 */
typedef Accumulation = {
	final local: String;
	final body: QueryNode;
	final use: Null<QueryNode>;
	final each: Null<QueryNode>;
};

/** A local's declarations in a function, its reads after a call, and how many uses it has that keep a fold from moving it. */
private typedef LocalUses = { final decls: Array<QueryNode>; final reads: Array<QueryNode>; final unclean: Int; };

/** The typedef field declaring a callback of an options structure, and the type it is written with. */
typedef DeclaredCallback = {
	final unit: ParsedUnit;
	final anon: QueryNode;
	final field: QueryNode;
	final type: Null<QueryNode>;
};

/** Where the callee calls one callback: the statement that calls it (with its guard) and the value it hands. */
typedef Handoff = {
	final slot: CallbackSlot;
	final param: QueryNode;
	final unit: QueryNode;
	final value: QueryNode;
	final declared: Null<DeclaredCallback>;
};

/**
 * A callback parameter of the function holding a call that the call hands on whole: the slot it fills there, the argument or
 * structure field carrying it and its list, the parameter, and that parameter as a slot of its own function.
 */
typedef Forwarded = {
	final slot: CallbackSlot;
	final element: QueryNode;
	final holder: QueryNode;
	final param: QueryNode;
	final own: CallbackSlot;
};

/** A callback a call passes: the argument or structure field carrying it, the call or structure holding that, and its value. */
typedef PassedCallback = { final element: QueryNode; final holder: QueryNode; final value: QueryNode; };

/** What a call passes for one callback of the function it names. */
enum CallbackPassing {

	Omitted;
	Given(passed: PassedCallback);

	/** The function building the options fills the field with a value of its own, which no caller sets. */
	Bound;

	/** The options are a value whose fields are not known; `shape` says what they are, for a reason. */
	Opaque(shape: String);

}

/** How the callee uses one callback. */
enum CallbackUse {

	Streaming;

	/** The callee stores the callback or hands it on, so it may run after the call returns and its result is not an out-parameter. */
	Escapes;

	Refused(reason: String);
	Handed(handoff: Handoff);

	/** The callee hands the callback on whole to `target`, as its `slot`, and that function calls it as a result or hands it on too. */
	Forwards(target: CallSite, slot: CallbackSlot);

}

/**
 * The one answer to "which calls of a project function pass a callback that only stores its argument into a
 * local the caller reads afterwards, or hands it to a method of a local,
 * and how does the function use that callback": over the run's `CallGraph`,
 * the calls each passes such a setter in, the function each names and every other call of it, and the one
 * call the function makes of each callback.
 */
@:nullSafety(Strict) final class CallbackScan {

	/** How many spellings of `RECORD_LOCAL` a caller is offered before the fold gives up. */
	private static inline final RECORD_LOCAL_TRIES: Int = 10;

	/** The name the record takes in a caller, numbered when the calling function already uses it. */
	private static final RECORD_LOCAL: String = 'r';

	/**
	 * The names the calls of `files` that pass a lambda only storing its parameter are written with: each callee's name and
	 * each options field holding such a lambda. Every caller, value reference and options typedef of such a callee names one of
	 * them, so the run's graph needs only the files that do.
	 */
	public static function setterNames(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin, seams: CallbackSeams
	): Set<String> {
		final names: Set<String> = new Set();
		for (item in CheckScan.parseAll(plugin, files)) walk(item.tree, node -> {
			final head: Null<QueryNode> = node.children[0];
			final named: Null<String> = head?.name;
			if (node.kind != seams.call || named == null || !passesSetter(node, item.tree, seams)) return;
			names.add(named);
			for (arg in node.children) if (arg.kind == seams.objectLiteral)
				for (field in arg.children) {
					final key: Null<String> = field.name;
					if (key != null && field.children.exists(v -> CallbackLambda.isSetterIn(v, item.tree, seams))) names.add(key);
				}
		});
		return names;
	}

	/**
	 * The calls in `files` the graph resolves to one project function each, with that function: any may pass a storing setter,
	 * itself or through the function building its options.
	 */
	public static function candidatesIn(
		graph: CallGraph, files: Array<{ file: String, source: String }>, seams: CallbackSeams
	): Array<CallSite> {
		final out: Array<CallSite> = [];
		for (entry in files) {
			final held: Null<ParsedUnit> = unitOf(graph, entry.file);
			if (held == null) continue;
			final unit: ParsedUnit = held;
			walk(unit.tree, node -> {
				final resolved: Null<Callee> = calleeOf(graph, unit, node, seams);
				if (resolved == null) return;
				final callee: Callee = resolved;
				out.push({ unit: unit, call: node, callee: callee });
			});
		}
		return out;
	}

	/**
	 * Every call of `callee` the graph resolves, and each place the function is named without a call or a call of its
	 * name resolves to nothing — a caller the census cannot see. A static function is named only through its type, so a
	 * call on a receiver of unknown type is no call of it.
	 */
	public static function censusOf(graph: CallGraph, callee: Callee, seams: CallbackSeams): CallCensus {
		final sites: Array<CallSite> = [];
		final unknown: Array<String> = [];
		for (edge in graph.inEdges(callee.id)) {
			final held: Null<ParsedUnit> = unitOf(graph, edge.file);
			final at: Null<Span> = edge.span;
			final call: Null<QueryNode> = held == null || at == null ? null : callAt(held, at, seams);
			if (held != null && call != null && (edge.kind == Call || edge.kind == Virtual)) {
				final unit: ParsedUnit = held;
				final site: QueryNode = call;
				sites.push({ unit: unit, call: site, callee: callee });
			} else if (edge.kind != Contains) {
				unknown.push(placeOf(graph, edge.file, at));
			}
		}
		for (u in graph.unresolved) {
			final name: Null<String> = switch u.reason {
				case UnboundName(bare): bare;
				case UnresolvedReceiver(member), DynamicReceiver(member): callee.shared ? null : member;
				case _: null;
			};
			if (name == callee.name) unknown.push(placeOf(graph, u.file, u.span));
		}
		return { sites: sites, unknown: unknown };
	}

	/** How `callee` uses the callback of `slot`. */
	public static function useOf(
		callee: Callee, slot: CallbackSlot, graph: CallGraph, symbols: () -> Null<SymbolIndex>, seams: CallbackSeams
	): CallbackUse {
		return useIn(callee, slot, graph, symbols, seams, []);
	}

	/**
	 * The setters `site`'s call passes, as arguments or as fields of a structure argument, written there or built by a function
	 * the argument calls. A method reference of a local is one only for a callback the function declares with a function type: a
	 * field of a local passed as data is no setter.
	 */
	public static function settersOf(
		site: CallSite, graph: CallGraph, bindings: CallbackArguments, seams: CallbackSeams
	): Array<StoringSetter> {
		final out: Array<StoringSetter> = [];
		final params: Array<QueryNode> = paramsOf(site.callee.fn, seams);
		for (i => arg in site.call.children.slice(1)) {
			final slots: Array<CallbackSlot> = CallbackFactory.fieldsOf(site.unit, arg, graph, seams).map(key -> slotOf(key, i, true));
			final name: Null<String> = params[i]?.name;
			if (name != null) slots.push(slotOf(name, i, false));
			for (slot in slots) switch CallbackFactory.passingOf(site, slot, graph, bindings, seams) {
				case Given(passed) if (handsSetter(passed.value, site, slot, graph, seams)):
					addSetter(out, slot, passed.element, passed.holder, passed.value, site, seams);
				case _:
			}
		}
		return out;
	}

	/** The argument of `call` carrying `slot`: the argument itself, or the structure field of that name; null when omitted. */
	public static function argumentOf(call: QueryNode, slot: CallbackSlot, seams: CallbackSeams): Null<QueryNode> {
		final arg: Null<QueryNode> = call.children[slot.index + 1];
		return arg == null || !slot.field || arg.kind != seams.objectLiteral
			? arg
			: arg.children.find(c -> c.kind == seams.objectField && c.name == slot.slot);
	}

	/**
	 * The statement `site`'s call stands in as its whole value: a call statement, a local's value, a returned value, an
	 * assignment's value.
	 */
	public static function statementOf(site: CallSite, seams: CallbackSeams): Null<QueryNode> {
		final call: QueryNode = site.call;
		final parent: Null<QueryNode> = TreePath.parentOf(site.unit.tree, call);
		if (parent == null) return null;
		if (parent.kind == seams.statement || parent.kind == seams.returnValue) return parent;
		if (seams.locals.contains(parent.kind) && parent.children[parent.children.length - 1] == call) return parent;
		final up: Null<QueryNode> = TreePath.parentOf(site.unit.tree, parent);
		return parent.kind == seams.assign && parent.children[1] == call && up != null && up.kind == seams.statement ? up : null;
	}

	/**
	 * A name for the record local that nothing in the function holding `site`'s call uses, or null. The name is reserved in
	 * `reserved` (keyed by that function) so another call there, of this fold or another fold of the run, never gets it too.
	 */
	public static function recordLocalOf(site: CallSite, reserved: Map<String, Set<String>>, seams: CallbackSeams): Null<String> {
		final fn: Null<QueryNode> = enclosing(site.call, site.unit.tree, seams.nested.concat(seams.functions));
		if (fn == null) return null;
		final key: String = CheckScan.spanKey(site.unit.file, spanOf(fn));
		final taken: Set<String> = reserved[key] ?? new Set();
		reserved[key] = taken;
		walk(fn, node -> {
			final name: Null<String> = node.name;
			if (name != null) taken.add(name);
		});
		for (i in 0...RECORD_LOCAL_TRIES) {
			final candidate: String = i == 0 ? RECORD_LOCAL : RECORD_LOCAL + i;
			if (taken.has(candidate)) continue;
			taken.add(candidate);
			return candidate;
		}
		return null;
	}

	/** Whether a function holding `site`'s call declares a parameter named `name`. */
	public static function declaresParam(site: CallSite, name: Null<String>, seams: CallbackSeams): Bool {
		final path: Array<QueryNode> = TreePath.pathTo(site.unit.tree, site.call) ?? [];
		final kinds: Array<String> = seams.nested.concat(seams.functions);
		return path.exists(node -> kinds.contains(node.kind) && paramsOf(node, seams).exists(p -> p.name == name));
	}

	/**
	 * The callback parameter of the member function directly holding `site`'s call that the call hands on whole as `slot`: the
	 * argument itself, or the structure field of that name; null for any other argument, or a call inside a nested function.
	 */
	public static function forwardedOf(site: CallSite, slot: CallbackSlot, seams: CallbackSeams): Null<Forwarded> {
		final element: Null<QueryNode> = argumentOf(site.call, slot, seams);
		final carried: Bool = element != null && (!slot.field || element.kind == seams.objectField);
		final value: Null<QueryNode> = if (!carried || element == null)
			null
		else if (slot.field)
			element.children[0]
		else
			element;
		// a call that is a lambda's whole body hands on the parameters of the function around that lambda
		final fn: Null<QueryNode> = enclosing(lambdaOf(site, seams) ?? site.call, site.unit.tree, seams.nested.concat(seams.functions));
		if (element == null || value == null || value.kind != seams.ident || fn == null) return null;
		final holding: QueryNode = fn;
		if (!seams.functions.contains(holding.kind)) return null;
		final params: Array<QueryNode> = paramsOf(holding, seams);
		for (i => param in params) if (param.name == value.name) {
			final holder: QueryNode = slot.field ? site.call.children[slot.index + 1] ?? site.call : site.call;
			return {
				slot: slot,
				element: element,
				holder: holder,
				param: param,
				own: slotOf(param.name ?? '', i, false)
			};
		}
		return null;
	}

	/** The slots of `site`'s callee its call fills with a parameter of the function holding it, handed on whole. */
	public static function forwardSlotsOf(site: CallSite, seams: CallbackSeams): Array<CallbackSlot> {
		final out: Array<CallbackSlot> = [];
		final params: Array<QueryNode> = paramsOf(site.callee.fn, seams);
		for (i => arg in site.call.children.slice(1)) {
			final named: Null<String> = params[i]?.name;
			final slots: Array<CallbackSlot> = if (arg.kind == seams.objectLiteral)
				[ for (field in arg.children) if (field.kind == seams.objectField && field.name != null) slotOf(field.name ?? '', i, true) ]
			else if (named != null)
				[slotOf(named, i, false)]
			else
				[];
			for (slot in slots) if (forwardedOf(site, slot, seams) != null) out.push(slot);
		}
		return out;
	}

	/**
	 * The project function directly holding the call of `site`, or the call carrying
	 * it out through a lambda, when the graph knows it as a callee; else null.
	 */
	public static function forwarderOf(graph: CallGraph, site: CallSite, seams: CallbackSeams): Null<Callee> {
		// a call carried out through a lambda is forwarded from the function holding the call that carries it
		final held: CallSite = carrierOf(graph, site, seams) ?? site;
		final id: Null<String> = graph.functionAt(held.unit.file, spanOf(held.call).from);
		final found: Null<Callee> = id == null ? null : calleeById(graph, id, seams);
		final holding: Null<QueryNode> = enclosing(held.call, held.unit.tree, seams.nested.concat(seams.functions));
		return found != null && holding != null && spanOf(found.fn).from == spanOf(holding).from ? found : null;
	}

	/** `Type.function` of the function holding `site`'s call, or its file. */
	public static function callerOf(site: CallSite, seams: CallbackSeams): String {
		final tree: QueryNode = site.unit.tree;
		final fnName: Null<String> = enclosing(site.call, tree, seams.functions)?.name;
		final ownerName: Null<String> = enclosing(site.call, tree, seams.containers)?.name;
		return fnName == null || ownerName == null ? ModuleScan.classpathPath(tree, site.unit.file) : '$ownerName.$fnName';
	}

	/** `file` as the graph holds it, or null. */
	public static function unitOf(graph: CallGraph, file: String): Null<ParsedUnit> {
		final source: Null<String> = graph.sourceOf(file);
		final tree: Null<QueryNode> = graph.treeOf(file);
		if (source == null || tree == null) return null;
		final text: String = source;
		final root: QueryNode = tree;
		return { file: file, source: text, tree: root };
	}

	public static function walk(node: QueryNode, visit: QueryNode -> Void): Void {
		visit(node);
		for (child in node.children) walk(child, visit);
	}

	public static function paramsOf(fn: QueryNode, seams: CallbackSeams): Array<QueryNode> {
		return fn.children.filter(c -> seams.params.contains(c.kind));
	}

	public static function bodyOf(fn: QueryNode, seams: CallbackSeams): Null<QueryNode> {
		return fn.children.find(c -> c.kind == seams.blockBody);
	}

	public static function spanOf(node: QueryNode): Span {
		return node.span ?? new Span(0, 0);
	}

	public static function textOf(source: String, node: QueryNode): String {
		final at: Span = spanOf(node);
		return source.substring(at.from, at.to);
	}

	/** The innermost node of `kinds` around `node` in `tree`, `node` itself left out. */
	public static function enclosing(node: QueryNode, tree: QueryNode, kinds: Array<String>): Null<QueryNode> {
		final path: Array<QueryNode> = TreePath.pathTo(tree, node) ?? [];
		path.pop();
		path.reverse();
		return path.find(n -> kinds.contains(n.kind));
	}

	public static function seamsOf(plugin: GrammarPlugin): Null<CallbackSeams> {
		final shape: RefShape = plugin.refShape();
		final constructs: Null<Constructs> = plugin.constructs();
		if (constructs == null) return null;
		final build: Constructs = constructs;
		return {
			plugin: plugin,
			shape: shape,
			build: build,
			call: shape.callKind,
			ident: shape.identKind,
			access: shape.fieldAccessKind,
			assign: shape.assignKind,
			writes: shape.writeParentKinds,
			lambdas: kindsOf(shape.lambdaKinds),
			nested: ShapeVocab.nestedFunctionKinds(shape),
			objectLiteral: shape.objectLiteralKind,
			objectField: shape.objectFieldKind,
			expressionBodies: kindsOf(shape.expressionBodyKinds),
			blocks: ShapeVocab.statementBlockKinds(shape),
			blockBody: shape.blockBodyKind,
			statement: shape.exprStatementKind,
			locals: kindsOf(shape.localDeclKinds),
			mutableLocals: kindsOf(shape.mutableLocalDeclKinds),
			functions: kindsOf(shape.functionKinds),
			params: kindsOf(shape.paramKinds),
			types: kindsOf(shape.typeAnnotationKinds),
			loops: ShapeVocab.loopKinds(shape),
			ifs: ShapeVocab.ifKinds(shape),
			tries: ShapeVocab.tryKinds(shape),
			conditionals: ShapeVocab.conditionalKinds(shape),
			inert: MemberKinds.sideEffectFreeExprKinds(shape).filter(k -> k != shape.identKind),
			equality: kindsOf(shape.equalityKinds),
			nullLiteral: shape.nullLiteralKind,
			returnValue: shape.returnStatementKind,
			voidName: shape.voidTypeName,
			containers: kindsOf(shape.visibilityContainerKinds),
			alias: shape.typeAliasDeclKind,
			anon: shape.anonTypeKind,
			fields: MemberKinds.withSetKinds(
				kindsOf(shape.plainStructureFieldKinds), [shape.structureVarFieldKind, shape.structureFinalFieldKind]
			),
			leads: kindsOf(shape.visibilityModifierKinds).concat(kindsOf(shape.modifierKinds)).concat(plugin.metaShape().metaKinds),
			staticKind: shape.staticModifierKind,
			privateKind: shape.privateModifierKind,
			upperInitial: shape.typeNamesUpperInitial == true
		};
	}

	/** The files of `project` whose tree names one of `names` anywhere: the only ones that can call, reference or declare them. */
	public static function naming(project: Array<SourceEntry>, names: Set<String>, plugin: GrammarPlugin): Array<SourceEntry> {
		return [
			for (item in CheckScan.parseAll(plugin, project)) if (namesAny(item.tree, names)) { file: item.file, source: item.source }
		];
	}

	/**
	 * The files of `project` naming `names`, `names` grown by every forwarding chain through them: a function that hands one of
	 * its parameters on whole to a call, when it or the call is named in `names`, adds both names and the fields handed on, so
	 * the callers of a forwarder and the function it forwards to are held too; and so does a function that builds an options
	 * structure around a callback parameter of its own, with the function its value is passed to.
	 */
	public static function holding(
		project: Array<SourceEntry>, names: Set<String>, plugin: GrammarPlugin, seams: CallbackSeams
	): Array<SourceEntry> {
		var held: Array<SourceEntry> = naming(project, names, plugin);
		var grew: Bool = true;
		function hold(name: String): Void {
			if (name == '' || names.has(name)) return;
			names.add(name);
			grew = true;
		}
		while (grew) {
			grew = false;
			final parsed: Array<ParsedUnit> = CheckScan.parseAll(plugin, held);
			for (tied in CallbackFactory.tiedTo(parsed, names, seams)) hold(tied);
			for (item in parsed) walk(item.tree, node -> {
				final fnName: String = node.name ?? '';
				if (!seams.functions.contains(node.kind) || fnName == '') return;
				final params: Array<String> = [ for (p in paramsOf(node, seams)) if (p.name != null) p.name ?? '' ];
				walk(node, inner -> {
					final head: String = (inner.kind == seams.call ? inner.children[0]?.name : null) ?? '';
					final keys: Array<String> = head == '' ? [] : forwardedKeys(inner, params, seams);
					if (keys.length == 0 || !(names.has(fnName) || names.has(head))) return;
					for (name in [fnName, head].concat(keys)) hold(name);
				});
			});
			if (grew) held = naming(project, names, plugin);
		}
		return held;
	}

	/** The lambda `site.call` is the whole expression body of, or null when the call sits anywhere else. */
	public static function lambdaOf(site: CallSite, seams: CallbackSeams): Null<QueryNode> {
		final parent: Null<QueryNode> = TreePath.parentOf(site.unit.tree, site.call);
		return parent != null && seams.lambdas.contains(parent.kind) && parent.children[parent.children.length - 1] == site.call
			? parent : null;
	}

	/**
	 * The call around a lambda whose whole expression body is `site.call`, when the function that call names takes the lambda
	 * as a function whose result is one of its own type parameters and returns that type parameter: what `site.call` returns
	 * then leaves as the value of that call. Null for any other place, a lambda of a fixed result type included.
	 */
	public static function carrierOf(graph: CallGraph, site: CallSite, seams: CallbackSeams): Null<CallSite> {
		final lambda: Null<QueryNode> = lambdaOf(site, seams);
		final parent: Null<QueryNode> = lambda == null ? null : TreePath.parentOf(site.unit.tree, lambda);
		final outer: Null<QueryNode> = parent != null && parent.kind == seams.call ? parent : null;
		if (lambda == null || outer == null) return null;
		final callee: Null<Callee> = calleeOf(graph, site.unit, outer, seams);
		final at: Int = outer.children.indexOf(lambda) - 1;
		final params: Array<QueryNode> = callee == null ? [] : paramsOf(callee.fn, seams);
		final declared: Null<QueryNode> = at >= 0 && at < params.length ? params[at].type : null;
		// the written result follows the parameters: a type parameter's bound is a type child before them
		final last: Int = callee == null || params.length == 0 ? -1 : callee.fn.children.indexOf(params[params.length - 1]);
		final returned: Null<QueryNode> = callee?.fn.children.slice(last + 1).find(c -> seams.types.contains(c.kind));
		if (callee == null || declared == null || returned == null) return null;
		final source: String = callee.unit.source;
		final key: Int = spanOf(callee.fn).from;
		final result: Null<String> = CallGraphNames.functionReturnSource(seams.plugin.typeSyntax(textOf(source, declared)));
		final generic: Array<String> = RunScan.typeParamNamesOf(seams.plugin, source)[key] ?? [];
		return result == null
			|| !generic.contains(result)
			|| textOf(source, returned) != result
			|| !freeToHold(callee, params, at, result, seams)
			? null : { unit: site.unit, call: outer, callee: callee };
	}

	/**
	 * The type of the one value a callback declared with the type `node` in `source` is handed, a nullable wrapper peeled off;
	 * null when `node` spells no function of one parameter.
	 */
	public static function handedTypeOf(source: String, node: Null<QueryNode>, seams: CallbackSeams): Null<TypeSyntax> {
		final written: Null<TypeSyntax> = node == null ? null : seams.plugin.typeSyntax(textOf(source, node));
		final fn: Null<TypeSyntax> = written?.wrapped(seams.shape.nullableWrapperTypeNames ?? []) ?? written;
		return switch fn?.shape {
			case Function([only], _, _): only.type;
			case _: null;
		};
	}

	/** The project function the graph resolves `call` to, when it is a call resolving to exactly one with a body. */
	public static function calleeOf(graph: CallGraph, unit: ParsedUnit, call: QueryNode, seams: CallbackSeams): Null<Callee> {
		// an expression starting with a call shares its start, and the graph would answer for that call
		final head: Null<QueryNode> = call.kind == seams.call ? call.children[0] : null;
		final targets: Array<String> = head == null ? [] : graph.callTargetsAt(unit.file, spanOf(call), spanOf(head));
		return targets.length == 1 ? calleeById(graph, targets[0], seams) : null;
	}

	/** `<file>:<line>` of `at`, for a reason. */
	public static function placeOf(graph: CallGraph, file: String, at: Null<Span>): String {
		final source: String = graph.sourceOf(file) ?? '';
		final named: String = ModuleScan.classpathPath(graph.treeOf(file), file);
		return at == null ? named : '$named:${source.lineOf(at.from)}';
	}

	/**
	 * The field `field` of the structure typedef `type`, written in `unit`, names, when the project declares exactly one so named.
	 */
	public static function fieldOf(
		type: Null<QueryNode>, field: String, unit: ParsedUnit, graph: CallGraph, seams: CallbackSeams
	): Null<DeclaredCallback> {
		final typeName: Null<String> = type?.name;
		final index: Null<SymbolIndex> = graph.index;
		if (type == null || typeName == null || index == null) return null;
		// the graph holds only the files naming the run's callees, so the declaration the written type binds is the index's answer
		final denoted: Array<ResolvedType> = index.refs.mayDenote(typeName, index.fileInfo(unit.file), spanOf(type).from);
		// a run scope may hold one file as a project and a library file at once: one declaring file is one declaration
		final files: Array<String> = [];
		for (d in denoted) files.pushUnique(d.file.file);
		final declaring: Null<ParsedUnit> = files.length == 1 ? unitOf(graph, files[0]) : null;
		if (declaring == null) return null;
		final held: ParsedUnit = declaring;
		final declared: Null<QueryNode> = held.tree.children.find(top -> top.name == SourceText.lastSegment(typeName));
		final anon: Null<QueryNode> = declared?.children.find(c -> c.kind == seams.anon);
		final member: Null<QueryNode> = anon?.children.find(c -> seams.fields.contains(c.kind) && c.name == field);
		if (anon == null || member == null) return null;
		final structure: QueryNode = anon;
		final declaration: QueryNode = member;
		// a field in the long form (`final f:T;`) holds its type on its binder, one in the short form (`f:T`) on itself
		return {
			unit: held,
			anon: structure,
			field: declaration,
			type: declaration.type ?? declaration.children[0]?.type
		};
	}

	/** The reads of the callback of `slot` in `body`: the parameter itself, or its field; null when the parameter is handed on whole. */
	private static function usesOf(
		body: QueryNode, paramName: String, slot: CallbackSlot, tree: QueryNode, seams: CallbackSeams
	): Null<Array<QueryNode>> {
		final uses: Array<QueryNode> = [];
		var whole: Bool = false;
		walk(body, node -> {
			if (node.kind != seams.ident || node.name != paramName) return;
			final parent: Null<QueryNode> = TreePath.parentOf(tree, node);
			final read: Bool = parent != null && parent.kind == seams.access && parent.children[0] == node;
			if (!slot.field)
				uses.push(node)
			else if (parent != null && read && parent.name == slot.slot)
				uses.push(parent)
			else if (!read)
				whole = true;
		});
		return whole ? null : uses;
	}

	/** The one call of the callback among `uses` and the null tests of it, or how the callee uses it otherwise. */
	private static function callOf(
		uses: Array<QueryNode>, body: QueryNode, slot: CallbackSlot, tree: QueryNode, seams: CallbackSeams
	): Either<CallbackUse, CallbackCall> {
		final invocations: Array<QueryNode> = [];
		final tests: Array<QueryNode> = [];
		for (use in uses) {
			if (repeats(use, body, tree, seams)) return Left(Streaming);
			final parent: Null<QueryNode> = TreePath.parentOf(tree, use);
			final called: Bool = parent != null && parent.kind == seams.call && parent.children[0] == use;
			final tested: Bool = parent != null
				&& seams.equality.contains(parent.kind)
				&& parent.children.exists(c -> c.kind == seams.nullLiteral);
			if (parent == null || !(called || tested)) return Left(Escapes);
			if (tested)
				tests.push(parent)
			else
				invocations.push(parent);
		}
		final paths: Array<Array<BranchStep>> = invocations.map(i -> BranchPaths.of(body, i, seams.conditionals));
		return if (invocations.length == 0)
			Left(Refused('it never calls \'${slot.slot}\''))
		else if (BranchPaths.mostOnOnePath(paths) > 1)
			Left(Refused('it may call \'${slot.slot}\' more than once in one run'))
		else if (invocations.length > 1)
			Left(Refused('it calls \'${slot.slot}\' at more than one site'))
		else
			Right({ call: invocations[0], tests: tests });
	}

	/** The handoff of the callback's one call `found`: the statement calling it, under its null guard when it has one. */
	private static function handoffOf(
		found: CallbackCall, param: QueryNode, declared: Null<DeclaredCallback>, slot: CallbackSlot, tree: QueryNode,
		purity: () -> Null<PurityCtx>, seams: CallbackSeams
	): CallbackUse {
		final value: Null<QueryNode> = found.call.children[1];
		final stmt: Null<QueryNode> = TreePath.parentOf(tree, found.call);
		if (value == null || found.call.children.length != 2) return Refused('it calls \'${slot.slot}\' with other than one value');
		if (stmt == null || stmt.kind != seams.statement) return Refused('it uses what \'${slot.slot}\' returns');
		final up: Null<QueryNode> = TreePath.parentOf(tree, stmt);
		final host: Null<QueryNode> = up != null && seams.blocks.contains(up.kind) && up.children.length == 1
			? TreePath.parentOf(tree, up) : up;
		final guard: Null<QueryNode> = host?.children[0];
		final guarded: Bool = host != null && guard != null
			&& seams.ifs.contains(host.kind)
			&& host.children.length == 2
			&& found.tests.contains(guard);
		if (found.tests.exists(t -> !guarded || t != guard)) return Refused('it tests \'${slot.slot}\' outside the guard of its one call');
		final handed: QueryNode = value;
		final ctx: Null<PurityCtx> = guarded ? purity() : null;
		// the fold evaluates the value for a caller that omits the callback too, so under a guard it must change nothing
		if (guarded && (ctx == null || !PurityScan.isPure(handed, ctx)))
			return Refused('the value handed to \'${slot.slot}\' is not provably side-effect-free');
		final at: QueryNode = host != null && guarded ? host : stmt;
		return Handed({
			slot: slot,
			param: param,
			unit: at,
			value: handed,
			declared: declared
		});
	}

	/**
	 * Add the setter `lambda` passes as `slot` when it stores into a local of the calling function that is read after the call,
	 * or hands its value to a method of a local the calling function declares before the call.
	 */
	private static function addSetter(
		out: Array<StoringSetter>, slot: CallbackSlot, element: QueryNode, holder: QueryNode, lambda: QueryNode, site: CallSite,
		seams: CallbackSeams
	): Void {
		final stored: Null<String> = CallbackLambda.storedLocal(lambda, seams);
		final pushed: Null<Accumulation> = stored == null ? CallbackLambda.accumulationOf(lambda, seams) : null;
		final named: Null<String> = stored ?? pushed?.local;
		// a call that is a lambda's whole body stores into the locals of the function around that lambda
		final fn: Null<QueryNode> = enclosing(lambdaOf(site, seams) ?? site.call, site.unit.tree, seams.nested.concat(seams.functions));
		if (named == null || fn == null) return;
		final local: String = named;
		final found: LocalUses = localUsesOf(fn, local, lambda, site, pushed != null, seams);
		final only: Null<QueryNode> = found.decls.length == 1 ? found.decls[0] : null;
		if (only == null) return;
		final decl: QueryNode = only;
		if (spanOf(decl).to > spanOf(site.call).from) return;
		if (pushed == null && (found.reads.length == 0 || !seams.mutableLocals.contains(decl.kind))) return;
		out.push({
			slot: slot,
			element: element,
			holder: holder,
			local: local,
			decl: decl,
			reads: found.reads,
			clean: found.unclean == 0,
			pushed: pushed
		});
	}

	/** Whether `call` in `tree` passes a setter, as an argument or as a field of a structure argument. */
	private static function passesSetter(call: QueryNode, tree: QueryNode, seams: CallbackSeams): Bool {
		return call.children.slice(1).exists(arg -> CallbackLambda.isSetterIn(arg, tree, seams) || (
			arg.kind == seams.objectLiteral && arg.children.exists(f -> f.children.exists(v -> CallbackLambda.isSetterIn(v, tree, seams)))
		));
	}

	/** The callee the graph node `id` stands for, when it is one declaration with a body in a type of the project. */
	private static function calleeById(graph: CallGraph, id: String, seams: CallbackSeams): Null<Callee> {
		final node: Null<FnNode> = graph.node(id);
		final declarations: Array<FnDeclaration> = graph.declarationsOf(id);
		final name: Null<String> = node?.name;
		if (node == null || name == null || node.isExternal || node.isBodyless || declarations.length != 1) return null;
		final unit: Null<ParsedUnit> = unitOf(graph, declarations[0].file);
		final fn: Null<QueryNode> = unit == null ? null : TreePath.withSpan(unit.tree, declarations[0].span);
		final owner: Null<QueryNode> = unit == null || fn == null ? null : TreePath.parentOf(unit.tree, fn);
		final ownerName: Null<String> = owner?.name;
		final contained: Bool = owner != null && seams.containers.contains(owner.kind);
		if (unit == null || fn == null || owner == null || ownerName == null || !contained) return null;
		final lead: Array<QueryNode> = MemberKinds.precedingModifiers(fn, owner, seams.leads);
		final shared: Bool = lead.exists(m -> m.kind == seams.staticKind);
		final held: ParsedUnit = unit;
		final declared: QueryNode = fn;
		final type: QueryNode = owner;
		final typeName: String = ownerName;
		final member: String = name;
		return {
			id: id,
			unit: held,
			owner: type,
			ownerName: typeName,
			fn: declared,
			name: member,
			shared: shared,
			known: shared || lead.exists(m -> m.kind == seams.privateKind)
		};
	}

	/** The call whose site the graph records as `at`: the call itself, or the call whose callee spans it. */
	private static function callAt(unit: ParsedUnit, at: Span, seams: CallbackSeams): Null<QueryNode> {
		final exact: Null<QueryNode> = TreePath.withSpan(unit.tree, at, seams.call);
		if (exact != null) return exact;
		final head: Null<QueryNode> = TreePath.withSpan(unit.tree, at);
		final parent: Null<QueryNode> = head == null ? null : TreePath.parentOf(unit.tree, head);
		return parent != null && parent.kind == seams.call && parent.children[0] == head ? parent : null;
	}

	private static function slotOf(slot: String, index: Int, field: Bool): CallbackSlot {
		return { slot: slot, index: index, field: field };
	}

	/**
	 * Whether `use` may run more than once a run of `body`: under a loop, or in a nested function `once` does not answer runs
	 * where it is written.
	 */
	private static function repeats(
		use: QueryNode, body: QueryNode, tree: QueryNode, seams: CallbackSeams, ?once: QueryNode -> Bool
	): Bool {
		final path: Array<QueryNode> = TreePath.pathTo(tree, use) ?? [];
		final from: Int = path.indexOf(body);
		return from < 0
			|| path.slice(from + 1)
				.exists(n -> seams.loops.contains(n.kind) || (seams.nested.contains(n.kind) && (once == null || !once(n))));
	}

	private static function kindsOf(kinds: Null<Array<String>>): Array<String> {
		return kinds ?? [];
	}

	/** Whether `node` or a node under it carries one of `names`. */
	private static function namesAny(node: QueryNode, names: Set<String>): Bool {
		final name: String = node.name ?? '';
		return names.has(name) || node.children.exists(c -> namesAny(c, names));
	}

	/** How `callee` uses the callback of `slot`, following a hand-on through the functions of `seen` no further. */
	private static function useIn(
		callee: Callee, slot: CallbackSlot, graph: CallGraph, symbols: () -> Null<SymbolIndex>, seams: CallbackSeams, seen: Array<String>
	): CallbackUse {
		final param: Null<QueryNode> = paramsOf(callee.fn, seams)[slot.index];
		final paramName: Null<String> = param?.name;
		final body: Null<QueryNode> = bodyOf(callee.fn, seams);
		if (param == null || paramName == null || body == null) return Refused('it has no parameter for \'${slot.slot}\' or no block body');
		final declared: Null<DeclaredCallback> = slot.field ? fieldOf(param.type, slot.slot, callee.unit, graph, seams) : null;
		if (slot.field && declared == null)
			return Refused('the type of its parameter \'$paramName\' declares no field \'${slot.slot}\' the run can see');
		final tree: QueryNode = callee.unit.tree;
		final uses: Null<Array<QueryNode>> = usesOf(body, paramName, slot, tree, seams);
		if (uses == null) return Refused('it hands its parameter \'$paramName\' on whole, so where \'${slot.slot}\' runs is not known');
		final only: Null<QueryNode> = !slot.field && uses.length == 1 ? uses[0] : null;
		// a hand-on in a lambda that is the whole body of a carried call runs where the call carrying it does
		final once: QueryNode -> Bool = lambda -> carries(lambda, callee, graph, seams);
		final on: Null<Forwarded> = only == null || repeats(only, body, tree, seams, once) ? null : handedOn(only, callee, seams);
		if (on != null) return forwardUse(callee, on, graph, symbols, seams, seen.concat([callee.id]));
		return switch callOf(uses, body, slot, tree, seams) {
			case Left(use): use;
			case Right(found):
				final purity: () -> Null<PurityCtx> = PurityScan.lazyContextOf(
					seams.plugin, callee.unit.source, tree, symbols, callee.unit.file
				);
				handoffOf(found, param, declared, slot, tree, purity, seams);
		};
	}

	/**
	 * The hand-on of `use`, the one use of a callback parameter of `callee`, when it is an argument of a call or a field of a
	 * structure argument of one, as `forwardedOf` reads that call; else null.
	 */
	private static function handedOn(use: QueryNode, callee: Callee, seams: CallbackSeams): Null<Forwarded> {
		final tree: QueryNode = callee.unit.tree;
		final parent: Null<QueryNode> = TreePath.parentOf(tree, use);
		if (parent == null) return null;
		final field: Bool = parent.kind == seams.objectField && parent.children[0] == use;
		final literal: Null<QueryNode> = field ? TreePath.parentOf(tree, parent) : null;
		final arg: QueryNode = literal != null && literal.kind == seams.objectLiteral ? literal : use;
		final call: Null<QueryNode> = field && literal == null ? null : TreePath.parentOf(tree, arg);
		final index: Int = call == null ? -1 : call.children.indexOf(arg) - 1;
		final key: Null<String> = field ? parent.name : null;
		if (call == null || call.kind != seams.call || index < 0 || (field && (arg == use || key == null))) return null;
		final held: QueryNode = call;
		final at: CallSite = { unit: callee.unit, call: held, callee: callee };
		return forwardedOf(at, slotOf(key ?? '', index, field), seams);
	}

	/**
	 * What handing a callback on as `on` makes of it: a hand-on when the function the call reaches calls it as a result or
	 * hands it on again, else an escape.
	 */
	private static function forwardUse(
		callee: Callee, on: Forwarded, graph: CallGraph, symbols: () -> Null<SymbolIndex>, seams: CallbackSeams, seen: Array<String>
	): CallbackUse {
		final call: QueryNode = on.holder.kind == seams.call ? on.holder : TreePath.parentOf(callee.unit.tree, on.holder) ?? on.holder;
		final target: Null<Callee> = calleeOf(graph, callee.unit, call, seams);
		if (target == null || seen.contains(target.id)) return Escapes;
		final into: Callee = target;
		final name: Null<String> = on.slot.field ? on.slot.slot : paramsOf(into.fn, seams)[on.slot.index]?.name;
		if (name == null) return Escapes;
		final slot: CallbackSlot = slotOf(name, on.slot.index, on.slot.field);
		return switch useIn(into, slot, graph, symbols, seams, seen) {
			case Handed(_), Forwards(_, _): Forwards({ unit: callee.unit, call: call, callee: into }, slot);
			case _: Escapes;
		};
	}

	/** What `call` hands on whole of `params`: an empty key for an argument, the field's name for a structure field. */
	private static function forwardedKeys(call: QueryNode, params: Array<String>, seams: CallbackSeams): Array<String> {
		final keys: Array<String> = [];
		final handed: QueryNode -> Bool = v -> v.kind == seams.ident && params.contains(v.name ?? '');
		for (arg in call.children.slice(1)) {
			if (handed(arg)) keys.push('');
			if (arg.kind == seams.objectLiteral)
				for (field in arg.children)
					if (field.kind == seams.objectField && field.children.exists(handed)) keys.push(field.name ?? '');
		}
		return keys;
	}

	/** Whether a written type names `name` anywhere in it: its head or any of its parts. */
	private static function namesType(type: Null<QueryNode>, name: String): Bool {
		if (type == null) return false;
		var found: Bool = false;
		walk(type, node -> if (node.name == name) found = true);
		return found;
	}

	/**
	 * Whether the type parameter `name` of `callee` may become any type, a record included: it has no bound, and no parameter
	 * but the one at `at` is typed by it.
	 */
	private static function freeToHold(callee: Callee, params: Array<QueryNode>, at: Int, name: String, seams: CallbackSeams): Bool {
		final spanInfo: Null<SpanTypeInfoProvider> = seams.plugin is SpanTypeInfoProvider ? cast seams.plugin : null;
		final key: Int = spanOf(callee.fn).from;
		final bounds: Null<Map<String, Array<String>>> = spanInfo?.spanTypeInfo(callee.unit.source).typeParamConstraints[key];
		if (spanInfo == null || (bounds != null && bounds.exists(name))) return false;
		for (i => p in params) if (i != at && namesType(p.type, name)) return false;
		return true;
	}

	/**
	 * The declarations of `local` in `fn` outside `lambda`, its reads after `site`'s call, and how many other uses it has. For
	 * an accumulator a use counts when the call could observe it: inside the statement of the call (the fold re-issues the
	 * call after it), or before it in a closure or as a value rather than through its own members.
	 */
	private static function localUsesOf(
		fn: QueryNode, local: String, lambda: QueryNode, site: CallSite, accumulates: Bool, seams: CallbackSeams
	): LocalUses {
		final callSpan: Span = spanOf(site.call);
		final around: Span = spanOf(statementAround(site, seams) ?? site.call);
		final scopes: Array<String> = seams.nested.concat(seams.functions);
		final decls: Array<QueryNode> = [];
		final reads: Array<QueryNode> = [];
		var unclean: Int = 0;
		walk(fn, node -> {
			// a structure value's field is named by its key, which no local binds; its value is a node of its own
			if (node.name != local || node.kind == seams.objectField || TreePath.covers(lambda, node.span)) return;
			if (seams.locals.contains(node.kind)) {
				decls.push(node);
				return;
			}
			final at: Span = spanOf(node);
			final parent: Null<QueryNode> = node.kind == seams.ident ? TreePath.parentOf(site.unit.tree, node) : null;
			if (accumulates) {
				final member: Bool = parent != null && parent.kind == seams.access
					&& parent.children[0] == node
					&& enclosing(node, site.unit.tree, scopes) == fn;
				if (at.from < around.to && (at.from >= around.from || !member)) unclean++;
				return;
			}
			final written: Bool = parent != null && seams.writes.contains(parent.kind) && parent.children[0] == node;
			if (node.kind != seams.ident || written || at.from < callSpan.to)
				unclean++
			else
				reads.push(node);
		});
		return { decls: decls, reads: reads, unclean: unclean };
	}

	/** The statement of a block that holds `site`'s call, or null. */
	private static function statementAround(site: CallSite, seams: CallbackSeams): Null<QueryNode> {
		final path: Array<QueryNode> = TreePath.pathTo(site.unit.tree, site.call) ?? [];
		var i: Int = path.length - 1;
		while (i > 0 && !seams.blocks.contains(path[i - 1].kind)) i--;
		return i > 0 ? path[i] : null;
	}

	/** Whether `lambda`, a nested function of `callee`, is the whole body of a call carried out through the call around it. */
	private static function carries(lambda: QueryNode, callee: Callee, graph: CallGraph, seams: CallbackSeams): Bool {
		final last: Null<QueryNode> = lambda.children[lambda.children.length - 1];
		if (last == null || last.kind != seams.call) return false;
		final call: QueryNode = last;
		return carrierOf(graph, { unit: callee.unit, call: call, callee: callee }, seams) != null;
	}

	/**
	 * Whether `value`, passed for `slot` at `site`, may be a setter: a lambda, or a method reference of a local for a
	 * callback the function declares with a function of one parameter, the only callback a lambda calling it abbreviates.
	 */
	private static function handsSetter(
		value: QueryNode, site: CallSite, slot: CallbackSlot, graph: CallGraph, seams: CallbackSeams
	): Bool {
		if (seams.lambdas.contains(value.kind)) return true;
		final param: Null<QueryNode> = CallbackLambda.referencedLocal(value, seams) == null
			? null : paramsOf(site.callee.fn, seams)[slot.index];
		if (param == null) return false;
		if (!slot.field) return handedTypeOf(site.callee.unit.source, param.type, seams) != null;
		final declared: Null<DeclaredCallback> = fieldOf(param.type, slot.slot, site.callee.unit, graph, seams);
		return declared != null && handedTypeOf(declared.unit.source, declared.type, seams) != null;
	}

}
