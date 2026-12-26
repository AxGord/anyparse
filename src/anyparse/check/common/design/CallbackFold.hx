package anyparse.check.common.design;

import anyparse.check.Check.CrossFileEdits;
import anyparse.check.common.design.CallbackFactory.FactoryPlan;
import anyparse.check.common.design.CallbackFactory.FactoryRoute;
import anyparse.check.common.design.CallbackScan.Accumulation;
import anyparse.check.common.design.CallbackScan.CallSite;
import anyparse.check.common.design.CallbackScan.CallbackSeams;
import anyparse.check.common.design.CallbackScan.Callee;
import anyparse.check.common.design.CallbackScan.DeclaredCallback;
import anyparse.check.common.design.CallbackScan.Forwarded;
import anyparse.check.common.design.CallbackScan.Handoff;
import anyparse.check.common.design.CallbackScan.ParsedUnit;
import anyparse.check.common.design.CallbackScan.StoringSetter;
import anyparse.ds.Set;
import anyparse.query.CallGraph;
import anyparse.query.CanonicalEdit;
import anyparse.query.Constructs;
import anyparse.query.ElementSpan;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.ShapeVocab;
import anyparse.query.SourceText;
import anyparse.query.TreePath;
import anyparse.query.TypeSyntax;
import anyparse.util.Compare;
import haxe.ds.Either;

using anyparse.util.Arrays;

/**
 * A caller of the folded function: the setters it passes, or the forwarder it is when it hands its own callbacks on, and
 * the call its value leaves through when it is the body of a lambda that call returns the result of, and what the fold takes
 * out of the factory building its options, per callback.
 */
typedef CallerPlan = {
	final site: CallSite;
	final setters: Array<StoringSetter>;
	final forward: Null<ForwardPlan>;
	final carrier: Null<CallSite>;
	final factories: Array<FactoryPlan>;
};

/** A caller that only hands its own callback parameters on to the folded function: itself, what it hands on, and its callers. */
typedef ForwardPlan = { final fn: Callee; final handed: Array<Forwarded>; final plans: Array<CallerPlan>; };

/** The type and the initial value a folded callback's record field and local take, read off the callers' locals. */
typedef LocalTyping = { final type: Built; final init: Null<Built>; };

/**
 * What the record of a fold holds: its type's name and fields, the locals the function declares for them, the values it
 * returns, and the fields a run of the function may leave holding nothing. A call's value is the record `whole` when it is
 * the record a forwarder extended, not the fold's own one holding the old result in a field.
 */
typedef FoldRecord = {
	final name: String;
	final nothing: Bool;
	final whole: Bool;
	final fields: Array<Parameter>;
	final locals: Array<Built>;
	final values: Array<FieldValue>;
	final skipped: Array<String>;
};

/**
 * The one answer to "what edits fold a function whose results leave through storing callbacks into one that
 * returns them": the record type and the rewritten function, its options type, and every caller reading the record.
 */
@:nullSafety(Strict) final class CallbackFold {

	/** The record field holding what the function returned before the fold. */
	private static final RESULT_FIELD: String = 'result';

	/** The suffix of the record type's name after the function's own. */
	private static final RECORD_SUFFIX: String = 'Result';

	/** The fold of `callee`: its edit set per file, or why the code or the grammar refuses one. */
	public static function foldOf(
		callee: Callee, handoffs: Array<Handoff>, plans: Array<CallerPlan>, graph: CallGraph, reserved: Map<String, Set<String>>,
		seams: CallbackSeams
	): Either<String, Array<CrossFileEdits>> {
		final returned: Null<QueryNode> = callee.fn.children.find(c -> seams.types.contains(c.kind));
		final body: Null<QueryNode> = CallbackScan.bodyOf(callee.fn, seams);
		if (returned == null || body == null) return Left('it declares no return type or no block body');
		final name: String = (seams.upperInitial ? capitalized(callee.name) : callee.name) + RECORD_SUFFIX;
		if (graph.declaredPathsOf(name).length > 0) return Left('a type named \'$name\' already exists');
		return switch recordOf(callee, returned, body, handoffs, everyPlan(plans), name, seams) {
			case Left(why): Left(why);
			case Right(record): editsOf(callee, returned, body, record, handoffs, plans, reserved, seams);
		};
	}

	/** Every return of `body`'s own function, nested functions left out: a return statement, or a node of `kinds` when given. */
	public static function returnsOf(body: QueryNode, seams: CallbackSeams, ?kinds: Array<String>): Array<QueryNode> {
		final out: Array<QueryNode> = [];
		final ends: Array<String> = kinds ?? ShapeVocab.returnStatementKinds(seams.shape);
		function visit(node: QueryNode): Void {
			if (ends.contains(node.kind))
				out.push(node)
			else if (!seams.nested.contains(node.kind))
				for (child in node.children) visit(child);
		}
		visit(body);
		return out;
	}

	/** What the record of the fold holds, or why the code or the grammar refuses it. */
	private static function recordOf(
		callee: Callee, returned: QueryNode, body: QueryNode, handoffs: Array<Handoff>, plans: Array<CallerPlan>, name: String,
		seams: CallbackSeams
	): Either<String, FoldRecord> {
		final nothing: Bool = seams.voidName != null && returned.name == seams.voidName && returned.children.length == 0;
		final record: FoldRecord = {
			name: name,
			nothing: nothing,
			whole: false,
			fields: [],
			locals: [],
			values: [],
			skipped: []
		};
		if (!nothing) {
			final type: Null<Built> = seams.build.typeRef(CallbackScan.textOf(callee.unit.source, returned));
			if (type == null) return Left('its return type is no type reference');
			final typed: Built = type;
			record.fields.push({ name: RESULT_FIELD, type: typed });
		}
		for (h in handoffs) {
			final why: Null<String> = addCallback(record, callee, h, body, plans, seams);
			if (why != null) return Left(why);
		}
		return Right(record);
	}

	/** Add the field, the local and the returned value of the callback `h` to `record`; null when added, else why not. */
	private static function addCallback(
		record: FoldRecord, callee: Callee, h: Handoff, body: QueryNode, plans: Array<CallerPlan>, seams: CallbackSeams
	): Null<String> {
		final name: String = h.slot.slot;
		if (name == RESULT_FIELD && !record.nothing) return 'a callback is named \'$RESULT_FIELD\' like the record\'s old result';
		if (usesName(body, name, h, seams)) return 'its body already uses the name \'$name\'';
		final setters: Array<StoringSetter> = [ for (p in plans) for (s in p.setters) if (s.slot.slot == name) s ];
		final pushed: Bool = setters.exists(s -> s.pushed != null);
		if (pushed && setters.exists(s -> s.pushed == null)) return 'one caller stores \'$name\' and another hands it to a method';
		// the callers' initial value moves into the function, where any name it holds would bind to something else
		if (setters.exists(s -> !namesNothing(initOf(s.decl), seams)) && !pushed)
			return 'a caller\'s local for \'$name\' starts from a value that names something';
		final once: Bool = reachedOnce(body, h.unit, seams);
		final typing: Null<LocalTyping> = pushed ? handedTyping(callee, h, once, seams) : localTyping(name, plans, seams);
		if (typing == null)
			return pushed
				? 'the type the function declares for \'$name\' is no function of one parameter'
				: 'the callers\' locals for \'$name\' are not declared with one type and one initial value';
		final local: Null<Built> = seams.build.local(Variable, name, typing.type, typing.init);
		final ref: Null<Built> = seams.build.reference(name);
		if (local == null || ref == null) return 'the grammar builds no local \'$name\'';
		final named: Built = ref;
		record.fields.push({ name: name, type: typing.type });
		record.locals.push(local);
		record.values.push({ name: name, value: named });
		if (pushed && !once) record.skipped.push(name);
		return null;
	}

	/** Every edit of the fold of `callee` into `record`, by file. */
	private static function editsOf(
		callee: Callee, returned: QueryNode, body: QueryNode, record: FoldRecord, handoffs: Array<Handoff>, plans: Array<CallerPlan>,
		reserved: Map<String, Set<String>>, seams: CallbackSeams
	): Either<String, Array<CrossFileEdits>> {
		final edits: Map<String, Array<FixEdit>> = [];
		final home: String = callee.unit.file;
		final why: Null<String> = calleeEdits(callee, returned, body, record, handoffs, editsIn(edits, home), seams)
			?? exitEdits(callee.unit.source, body, record, editsIn(edits, home), seams);
		if (why != null) return Left(why);
		optionsEdits(handoffs, edits, seams);
		final spelled: String = CallbackScan.textOf(callee.unit.source, returned);
		final refused: Null<String> = plansEdits(plans, spelled, home, record, edits, reserved, seams);
		if (refused != null) return Left(refused);
		factoryEdits(everyPlan(plans).flatMap(p -> p.factories), edits, seams);
		final files: Array<String> = [ for (file in edits.keys()) file ];
		files.sort(Compare.compareString);
		return Right(files.map(file -> sliceOf(file, edits)));
	}

	/**
	 * The edits of the function itself: the record type beside its type, the record as its return type, its positional
	 * callbacks gone, each callback's local declared first and each call of it storing the value instead.
	 */
	private static function calleeEdits(
		callee: Callee, returned: QueryNode, body: QueryNode, record: FoldRecord, handoffs: Array<Handoff>, into: Array<FixEdit>,
		seams: CallbackSeams
	): Null<String> {
		final build: Constructs = seams.build;
		final source: String = callee.unit.source;
		final top: Null<QueryNode> = topOf(callee.owner, callee.unit);
		final declared: Null<Built> = build.structureType(record.name, record.fields);
		final typed: Null<Built> = build.typeRef(record.name);
		final first: Null<QueryNode> = body.children[0];
		if (top == null || declared == null || typed == null) return 'the grammar builds no record type \'${record.name}\'';
		if (first == null) return 'its body is empty';
		final end: Int = CallbackScan.spanOf(top).to;
		into.push({ span: new Span(end, end), text: '\n\n${declared.text}' });
		into.push({ span: CallbackScan.spanOf(returned), text: typed.text });
		final positional: Array<QueryNode> = [ for (h in handoffs) if (!h.slot.field) h.param ];
		for (cut in cutsOf(source, callee.fn, CallbackScan.paramsOf(callee.fn, seams), positional, seams)) into.push(cut);
		for (h in handoffs) {
			final ref: Null<Built> = build.reference(h.slot.slot);
			final handed: Null<Built> = build.copied(source, CallbackScan.spanOf(h.value), Expression);
			final stored: Null<Built> = ref == null || handed == null ? null : build.assignment(ref, handed);
			if (stored == null) return 'the grammar builds no assignment of \'${h.slot.slot}\'';
			into.push({ span: CallbackScan.spanOf(h.unit), text: stored.text });
		}
		final indent: String = SourceText.lineIndentAt(source, CallbackScan.spanOf(first).from);
		place(into, CallbackScan.spanOf(first).from, record.locals.map(local -> '${local.text}\n$indent').join(''), false);
		return null;
	}

	/** The edits making every exit of `body` return the record, and one more at its end when it returned nothing; null, else why not. */
	private static function exitEdits(
		source: String, body: QueryNode, record: FoldRecord, into: Array<FixEdit>, seams: CallbackSeams
	): Null<String> {
		final returns: Array<QueryNode> = returnsOf(body, seams);
		for (exit in returns) {
			final old: Null<QueryNode> = exit.kind == seams.returnValue ? exit.children[0] : null;
			if (old == null && !record.nothing) return 'it returns without a value';
			final kept: Null<Built> = old == null ? null : seams.build.copied(source, CallbackScan.spanOf(old), Expression);
			final carried: Array<FieldValue> = [];
			if (kept != null) {
				final value: Built = kept;
				carried.push({ name: RESULT_FIELD, value: value });
			}
			final stmt: Null<Built> = old != null && kept == null ? null : returnOf(carried.concat(record.values), seams.build);
			if (stmt == null) return 'the grammar builds no return of the record';
			into.push({ span: CallbackScan.spanOf(exit), text: stmt.text });
		}
		final last: Null<QueryNode> = body.children[body.children.length - 1];
		if (!record.nothing || last == null || returns.contains(last)) return null;
		final closing: Null<Built> = returnOf(record.values, seams.build);
		if (closing == null) return 'the grammar builds no return of the record';
		final at: Span = CallbackScan.spanOf(last);
		place(into, at.to, '\n${SourceText.lineIndentAt(source, at.from)}${closing.text}', true);
		return null;
	}

	/** The edits taking the callbacks the options types declare out of them. */
	private static function optionsEdits(handoffs: Array<Handoff>, edits: Map<String, Array<FixEdit>>, seams: CallbackSeams): Void {
		final anons: Array<QueryNode> = [];
		for (h in handoffs) {
			final declared: Null<DeclaredCallback> = h.declared;
			if (declared == null || anons.contains(declared.anon)) continue;
			anons.push(declared.anon);
			final removed: Array<QueryNode> = [ for (o in handoffs) {
				final d: Null<DeclaredCallback> = o.declared;
				if (d != null && d.anon == declared.anon) d.field;
			} ];
			final members: Array<QueryNode> = declared.anon.children.filter(c -> seams.fields.contains(c.kind));
			final into: Array<FixEdit> = editsIn(edits, declared.unit.file);
			for (cut in cutsOf(declared.unit.source, declared.anon, members, removed, seams)) into.push(cut);
		}
	}

	/** Push the edits turning the call of `plan` into a read of the record; null when written, else why not. */
	private static function callerEdits(
		plan: CallerPlan, record: FoldRecord, into: Array<FixEdit>, reserved: Map<String, Set<String>>, seams: CallbackSeams
	): Null<String> {
		final site: CallSite = plan.site;
		final label: String = CallbackScan.callerOf(site, seams);
		final callSpan: Span = CallbackScan.spanOf(site.call);
		if (plan.forward != null) {
			// the call is the value the caller returns, so nothing after it could read what a setter stored
			if (plan.setters.length > 0) return 'the caller $label hands one callback on and stores another';
			final stripped: Null<Built> = strippedCall(plan, seams);
			if (stripped == null) return 'the call in the caller $label cannot be written without the callbacks it hands on';
			into.push({ span: callSpan, text: stripped.text });
			return null;
		}
		if (plan.setters.length != 0) return switch hoistEdits(plan, record, into, reserved, seams) {
			case Left(why): why;
			case Right(_): null;
		};
		if (record.whole) return null;
		final whole: Null<Built> = record.nothing ? null : seams.build.copied(site.unit.source, callSpan, Expression);
		final read: Null<Built> = whole == null ? null : seams.build.qualified(whole, RESULT_FIELD);
		if (read != null) into.push({ span: callSpan, text: read.text });
		return record.nothing || read != null ? null : 'the grammar builds no read of the result in the caller $label';
	}

	/**
	 * Push the edits hoisting the call of `plan`, stripped of the setters it passes and the callbacks it hands on, into a record
	 * local ahead of its statement, its value read off the record, and each setter's value read off the record too: the
	 * reference to the local, or why not.
	 */
	private static function hoistEdits(
		plan: CallerPlan, record: FoldRecord, into: Array<FixEdit>, reserved: Map<String, Set<String>>, seams: CallbackSeams
	): Either<String, Built> {
		final site: CallSite = plan.site;
		final build: Constructs = seams.build;
		final label: String = CallbackScan.callerOf(site, seams);
		// a call carried out through a lambda is hoisted with the call around it, whose value the record now is
		final hoisted: CallSite = plan.carrier ?? site;
		final name: Null<String> = CallbackScan.recordLocalOf(hoisted, reserved, seams);
		final stmt: Null<QueryNode> = CallbackScan.statementOf(hoisted, seams);
		final call: Null<Built> = carriedCall(plan, seams);
		final local: Null<Built> = name == null || call == null ? null : build.local(Constant, name, null, call);
		final ref: Null<Built> = name == null ? null : build.reference(name);
		if (stmt == null || local == null || ref == null)
			return Left('the call in the caller $label cannot be hoisted into a record local');
		final at: Span = CallbackScan.spanOf(stmt);
		final result: Null<Built> = if (record.whole)
			ref
		else if (record.nothing)
			null
		else
			build.qualified(ref, RESULT_FIELD);
		final reissued: Null<Array<Built>> = reissuedOf(plan, ref, record.skipped, seams);
		if (reissued == null) return Left('the grammar builds no call of the caller $label\'s methods on the record');
		final indent: String = SourceText.lineIndentAt(site.unit.source, at.from);
		// a value handed to a method of a local is handed right after the call, ahead of the rest of its statement
		final after: String = reissued.map(r -> '\n$indent${r.text}').join('');
		if (stmt.kind == seams.statement) {
			into.push({ span: at, text: local.text + after });
		} else if (result != null) {
			into.push({ span: new Span(at.from, at.from), text: '${local.text}$after\n$indent' });
			into.push({ span: CallbackScan.spanOf(hoisted.call), text: result.text });
		} else {
			return Left('the caller $label uses the value of a call that returns nothing');
		}
		final why: Null<String> = readEdits(plan, ref, into, label, seams);
		return why == null ? Right(ref) : Left(why);
	}

	/**
	 * Push the edits making the forwarder of `forward`, whose call `site` is the value it returns, return `record`: the record as
	 * its return type unless its callers read the record whole, the parameters it handed on gone. It must declare the return type
	 * spelled `spelled`, and share `home`, the module declaring the record, when that is known; null when written, else why not.
	 */
	private static function forwarderEdits(
		site: CallSite, forward: ForwardPlan, spelled: String, home: Null<String>, record: FoldRecord, edits: Map<String, Array<FixEdit>>,
		seams: CallbackSeams
	): Null<String> {
		final fn: Callee = forward.fn;
		final label: String = CallbackScan.callerOf(site, seams);
		final returned: Null<QueryNode> = fn.fn.children.find(c -> seams.types.contains(c.kind));
		if (returned == null || CallbackScan.textOf(fn.unit.source, returned) != spelled)
			return 'the caller $label hands callbacks on and returns another type';
		if (home != null && fn.unit.file != home)
			return 'the caller $label hands callbacks on from another module than the one declaring \'${record.name}\'';
		final into: Array<FixEdit> = editsIn(edits, fn.unit.file);
		if (!record.whole) {
			final typed: Null<Built> = seams.build.typeRef(record.name);
			if (typed == null) return 'the grammar builds no record type \'${record.name}\'';
			into.push({ span: CallbackScan.spanOf(returned), text: typed.text });
		}
		final params: Array<QueryNode> = CallbackScan.paramsOf(fn.fn, seams);
		for (cut in cutsOf(fn.unit.source, fn.fn, params, forward.handed.map(h -> h.param), seams)) into.push(cut);
		return null;
	}

	/**
	 * The call of `plan` without the setters it passes and the callbacks it hands on, or null when a cut leaves it or the
	 * grammar does not read it back.
	 */
	private static function strippedCall(plan: CallerPlan, seams: CallbackSeams): Null<Built> {
		final site: CallSite = plan.site;
		final source: String = site.unit.source;
		final callSpan: Span = CallbackScan.spanOf(site.call);
		final cuts: Array<FixEdit> = [];
		final gone: Array<{ element: QueryNode, holder: QueryNode }> = [ for (s in plan.setters) { element: s.element, holder: s.holder } ];
		final forward: Null<ForwardPlan> = plan.forward;
		if (forward != null) for (h in forward.handed) gone.push({ element: h.element, holder: h.holder });
		final holders: Array<QueryNode> = gone.map(g -> g.holder).distinct();
		for (holder in holders) {
			final elements: Array<QueryNode> = holder.kind == seams.call
				? holder.children.slice(1)
				: holder.children.filter(c -> c.kind == seams.objectField);
			final removed: Array<QueryNode> = [ for (g in gone) if (g.holder == holder) g.element ];
			for (cut in cutsOf(source, holder, elements, removed, seams)) cuts.push(cut);
		}
		if (cuts.exists(c -> c.span.from < callSpan.from || c.span.to > callSpan.to)) return null;
		final stripped: String = CanonicalEdit.applyEdits(
			source.substring(callSpan.from, callSpan.to),
			[ for (c in cuts) { span: new Span(c.span.from - callSpan.from, c.span.to - callSpan.from), text: c.text } ]
		);
		return seams.build.copied(stripped, new Span(0, stripped.length), Expression);
	}

	/** Push the edits reading each setter's value off the record `ref` and removing the local it stored into; null, else why not. */
	private static function readEdits(
		plan: CallerPlan, ref: Built, into: Array<FixEdit>, label: String, seams: CallbackSeams
	): Null<String> {
		final site: CallSite = plan.site;
		final regions: () -> Array<LexRegion> = ElementSpan.lazyRegions(site.unit.source, seams.plugin);
		for (s in plan.setters) if (s.pushed == null) {
			final read: Null<Built> = seams.build.qualified(ref, s.slot.slot);
			if (read == null) return 'the grammar builds no read of \'${s.slot.slot}\' in the caller $label';
			for (r in s.reads) into.push({ span: CallbackScan.spanOf(r), text: read.text });
			final holder: Null<QueryNode> = TreePath.parentOf(site.unit.tree, s.decl);
			final cut: Span = ElementSpan.elementCut(
				site.unit.source, s.decl, holder, CallbackScan.spanOf(s.decl), true, regions, seams.shape, [s.decl]
			)
				.span;
			into.push({ span: cut, text: '' });
		}
		return null;
	}

	/**
	 * The edits removing `removed` from the separated list `elements` of `holder`. A lone element goes with its own separator
	 * and lines (`ElementSpan.elementCut`); a run of neighbours goes as one span up to the next kept element, or from the
	 * previous kept one when the run ends the list, so two cuts never claim one separator.
	 */
	private static function cutsOf(
		source: String, holder: QueryNode, elements: Array<QueryNode>, removed: Array<QueryNode>, seams: CallbackSeams
	): Array<FixEdit> {
		final regions: () -> Array<LexRegion> = ElementSpan.lazyRegions(source, seams.plugin);
		final out: Array<FixEdit> = [];
		var i: Int = 0;
		while (i < elements.length) {
			if (!removed.contains(elements[i])) {
				i++;
				continue;
			}
			var j: Int = i;
			while (j + 1 < elements.length && removed.contains(elements[j + 1])) j++;
			final first: QueryNode = elements[i];
			final span: Span = if (i == j)
				ElementSpan.elementCut(source, first, holder, CallbackScan.spanOf(first), true, regions, seams.shape, removed).span
			else if (j + 1 < elements.length)
				new Span(startOf(first, holder), startOf(elements[j + 1], holder))
			else if (i > 0)
				new Span(CallbackScan.spanOf(elements[i - 1]).to, CallbackScan.spanOf(elements[j]).to)
			else
				new Span(startOf(first, holder), CallbackScan.spanOf(elements[j]).to);
			out.push({ span: span, text: '' });
			i = j + 1;
		}
		return out;
	}

	/** The type and initial value every caller's local for `name` declares, when they all declare the same; else null. */
	private static function localTyping(name: String, plans: Array<CallerPlan>, seams: CallbackSeams): Null<LocalTyping> {
		var typing: Null<LocalTyping> = null;
		var typeText: String = '';
		var initText: Null<String> = null;
		for (plan in plans) for (s in plan.setters) if (s.slot.slot == name) {
			final source: String = plan.site.unit.source;
			final type: Null<QueryNode> = s.decl.type;
			if (type == null) return null;
			final init: Null<QueryNode> = initOf(s.decl);
			final spelled: String = CallbackScan.textOf(source, type);
			final value: Null<String> = init == null ? null : CallbackScan.textOf(source, init);
			if (typing == null) {
				final built: Null<Built> = seams.build.typeRef(spelled);
				final start: Null<Built> = init == null ? null : seams.build.copied(source, CallbackScan.spanOf(init), Expression);
				if (built == null || (init != null && start == null)) return null;
				typing = { type: built, init: start };
				typeText = spelled;
				initText = value;
			} else if (spelled != typeText || value != initText) {
				return null;
			}
		}
		return typing;
	}

	/** The value a local declaration starts with, or null. */
	private static function initOf(decl: QueryNode): Null<QueryNode> {
		final last: Null<QueryNode> = decl.children[decl.children.length - 1];
		return last == null || last == decl.type ? null : last;
	}

	/** Whether `body` already names `name` anywhere the fold would not replace. */
	private static function usesName(body: QueryNode, name: String, h: Handoff, seams: CallbackSeams): Bool {
		var used: Bool = false;
		CallbackScan.walk(body, node -> {
			if (
				node.name == name
				&& (node.kind == seams.ident || seams.locals.contains(node.kind) || seams.params.contains(node.kind))
				&& !TreePath.covers(h.unit, node.span)
			)
				used = true;
		});
		return used;
	}

	/** `plans` and the callers' plans of every forwarder among them, all the way up. */
	private static function everyPlan(plans: Array<CallerPlan>): Array<CallerPlan> {
		final out: Array<CallerPlan> = [];
		for (plan in plans) {
			out.push(plan);
			final forward: Null<ForwardPlan> = plan.forward;
			if (forward != null) for (up in everyPlan(forward.plans)) out.push(up);
		}
		return out;
	}

	/** Put `text` at `at`: into the edit that starts there (`after` false) or ends there (`after` true), else as an insert. */
	private static function place(edits: Array<FixEdit>, at: Int, text: String, after: Bool): Void {
		if (text == '') return;
		for (edit in edits) if (edit.span.from < edit.span.to && (after ? edit.span.to == at : edit.span.from == at)) {
			edit.text = after ? edit.text + text : text + edit.text;
			return;
		}
		edits.push({ span: new Span(at, at), text: text });
	}

	/** The statement returning a structure of `values`, or null. */
	private static function returnOf(values: Array<FieldValue>, build: Constructs): Null<Built> {
		final literal: Null<Built> = build.structureLiteral(values);
		return literal == null ? null : build.returning(literal);
	}

	/** The edits of `file` as one slice of the fold. */
	private static function sliceOf(file: String, edits: Map<String, Array<FixEdit>>): CrossFileEdits {
		return { file: file, edits: edits[file] ?? [] };
	}

	private static function editsIn(edits: Map<String, Array<FixEdit>>, file: String): Array<FixEdit> {
		final existing: Null<Array<FixEdit>> = edits[file];
		if (existing != null) return existing;
		final fresh: Array<FixEdit> = [];
		edits[file] = fresh;
		return fresh;
	}

	/** The top-level declaration holding `node`. */
	private static function topOf(node: QueryNode, unit: ParsedUnit): Null<QueryNode> {
		return unit.tree.children.find(top -> top == node || TreePath.covers(top, node.span));
	}

	/** Where `node`'s declaration starts, its leading modifiers and annotations included. */
	private static function startOf(node: QueryNode, holder: QueryNode): Int {
		return ElementSpan.declGroupSpan(node, holder, CallbackScan.spanOf(node)).from;
	}

	private static function capitalized(name: String): String {
		return name.charAt(0).toUpperCase() + name.substr(1);
	}

	/** Whether `value` is absent or built only of literals and pure operators, so it means the same in any scope. */
	private static function namesNothing(value: Null<QueryNode>, seams: CallbackSeams): Bool {
		return value == null || (seams.inert.contains(value.kind) && value.children.foreach(c -> namesNothing(c, seams)));
	}

	/** The call a caller's record local takes: the stripped call, or the call carrying it with the stripped call as its lambda's body. */
	private static function carriedCall(plan: CallerPlan, seams: CallbackSeams): Null<Built> {
		final stripped: Null<Built> = strippedCall(plan, seams);
		final carrier: Null<CallSite> = plan.carrier;
		if (carrier == null || stripped == null) return stripped;
		final outer: Span = CallbackScan.spanOf(carrier.call);
		final inner: Span = CallbackScan.spanOf(plan.site.call);
		final source: String = plan.site.unit.source;
		final text: String = CanonicalEdit.applyEdits(source.substring(outer.from, outer.to), [{
			span: new Span(inner.from - outer.from, inner.to - outer.from),
			text: stripped.text
		}]);
		return seams.build.copied(text, new Span(0, text.length), Expression);
	}

	/**
	 * The type and initial value of the record field and local of a callback whose callers hand its value to a method, read
	 * off the type the function declares for it: its one parameter's type, admitting nothing and starting from it unless
	 * every run calls it (`once`).
	 */
	private static function handedTyping(callee: Callee, h: Handoff, once: Bool, seams: CallbackSeams): Null<LocalTyping> {
		final declared: Null<DeclaredCallback> = h.declared;
		final handed: Null<TypeSyntax> = declared == null
			? CallbackScan.handedTypeOf(callee.unit.source, h.param.type, seams)
			: CallbackScan.handedTypeOf(declared.unit.source, declared.type, seams);
		final type: Null<Built> = handed == null ? null : seams.build.typeRef(handed.text);
		if (type == null || once) return type == null ? null : { type: type, init: null };
		final wide: Null<Built> = seams.build.nullable(type);
		final none: Null<Built> = seams.build.absent();
		return wide == null || none == null ? null : { type: wide, init: none };
	}

	/**
	 * Whether every run of `body` that returns reaches `unit` once the fold has dropped its null guard: only blocks hold it
	 * (no branch, case, loop or try around it) and no exit comes before it.
	 */
	private static function reachedOnce(body: QueryNode, unit: QueryNode, seams: CallbackSeams): Bool {
		final path: Array<QueryNode> = TreePath.pathTo(body, unit) ?? [];
		return path.length > 1
			&& path.slice(1, path.length - 1).foreach(n -> seams.blocks.contains(n.kind))
			&& !returnsOf(body, seams).exists(exit -> CallbackScan.spanOf(exit).from < CallbackScan.spanOf(unit).from);
	}

	/**
	 * The statements running what each setter of `plan` that hands its value to a method of a local ran, on the field of the
	 * record `ref` instead, under a test that the field holds a value when `skipped` names it; null when the grammar builds one
	 * not.
	 */
	private static function reissuedOf(plan: CallerPlan, ref: Built, skipped: Array<String>, seams: CallbackSeams): Null<Array<Built>> {
		final build: Constructs = seams.build;
		final source: String = plan.site.unit.source;
		final out: Array<Built> = [];
		for (s in plan.setters) {
			final pushed: Null<Accumulation> = s.pushed;
			if (pushed == null) continue;
			final guarded: Bool = skipped.contains(s.slot.slot);
			final read: Null<Built> = build.qualified(ref, s.slot.slot);
			final stmt: Null<Built> = read == null ? null : reissued(pushed, read, source, build);
			final test: Null<Built> = read == null || !guarded ? null : build.nullTest(read, false);
			final kept: Null<Built> = if (!guarded)
				stmt
			else if (stmt == null || test == null)
				null
			else
				build.conditional(test, stmt);
			if (kept == null) return null;
			out.push(kept);
		}
		return out;
	}

	/**
	 * The statement running what `pushed` ran on `read` in place of the parameter: its call with `read` as the argument, or
	 * its loop over `read` around the same call per element; null when the grammar builds it not.
	 */
	private static function reissued(pushed: Accumulation, read: Built, source: String, build: Constructs): Null<Built> {
		final each: Null<QueryNode> = pushed.each;
		final binder: Null<String> = pushed.body.name;
		final use: Null<QueryNode> = pushed.use;
		if (use == null) {
			// a method reference is called with the value, as the lambda it abbreviates calls it
			final method: Null<Built> = build.copied(source, CallbackScan.spanOf(pushed.body), Expression);
			final handed: Null<Built> = method == null ? null : build.call(method, [read]);
			return handed == null ? null : build.evaluating(handed);
		}
		if (each == null) {
			final run: Null<Built> =
				build.substituted(source, CallbackScan.spanOf(pushed.body), CallbackScan.spanOf(use), read, Expression);
			return run == null ? null : build.evaluating(run);
		}
		final call: Null<Built> = build.copied(source, CallbackScan.spanOf(each), Expression);
		final step: Null<Built> = call == null ? null : build.evaluating(call);
		return step == null || binder == null ? null : build.forEach(binder, read, step);
	}

	/**
	 * Push the edits of each caller of `plans` reading `record`, and of the callers of each forwarder among them, all the way up.
	 * A forwarder that only returns the call's value returns the record too, declared as `spelled` and in `home` when that is
	 * known; one returning a structure value extends the record type it declares, which its own callers then read whole. Null
	 * when written, else why not.
	 */
	private static function plansEdits(
		plans: Array<CallerPlan>, spelled: String, home: Null<String>, record: FoldRecord, edits: Map<String, Array<FixEdit>>,
		reserved: Map<String, Set<String>>, seams: CallbackSeams
	): Null<String> {
		for (plan in plans) {
			final forward: Null<ForwardPlan> = plan.forward;
			final into: Array<FixEdit> = editsIn(edits, plan.site.unit.file);
			final why: Null<String> = if (forward == null)
				callerEdits(plan, record, into, reserved, seams)
			else if (returnsCall(plan.site, forward, seams))
				callerEdits(plan, record, into, reserved, seams)
					?? forwarderEdits(plan.site, forward, spelled, home, record, edits, seams)
					?? plansEdits(forward.plans, spelled, home, record, edits, reserved, seams)
			else switch extensionOf(plan, forward, record, into, reserved, seams) {
				case Left(refused): refused;
				case Right(extended): plansEdits(forward.plans, extended, null, wholeOf(record, extended), edits, reserved, seams);
			};
			if (why != null) return why;
		}
		return null;
	}

	/** Whether the forwarder of `forward` does nothing but return the value of the call of `site`. */
	private static function returnsCall(site: CallSite, forward: ForwardPlan, seams: CallbackSeams): Bool {
		final stmt: Null<QueryNode> = CallbackScan.statementOf(site, seams);
		final body: Null<QueryNode> = CallbackScan.bodyOf(forward.fn.fn, seams);
		final exits: Array<QueryNode> = body == null ? [] : returnsOf(body, seams);
		return stmt != null && stmt.kind == seams.returnValue && exits.length == 1 && exits[0] == stmt;
	}

	/** `record` as the record type `name` a forwarder extended with its fields, which the value of a call is whole. */
	private static function wholeOf(record: FoldRecord, name: String): FoldRecord {
		return {
			name: name,
			nothing: false,
			whole: true,
			fields: record.fields,
			locals: record.locals,
			values: record.values,
			skipped: record.skipped
		};
	}

	/**
	 * Push the edits extending the record type the forwarder of `forward` declares in its module and returns as a structure
	 * value: each callback it hands on becomes a field of the type and of every value it returns, read off `record`, which its
	 * call of the folded function, hoisted into a local, now gives; the parameters it handed on go. Answers the type as the
	 * forwarder spells it, or why not.
	 */
	private static function extensionOf(
		plan: CallerPlan, forward: ForwardPlan, record: FoldRecord, into: Array<FixEdit>, reserved: Map<String, Set<String>>,
		seams: CallbackSeams
	): Either<String, String> {
		final fn: Callee = forward.fn;
		final source: String = fn.unit.source;
		final label: String = CallbackScan.callerOf(plan.site, seams);
		final returned: Null<QueryNode> = fn.fn.children.find(c -> seams.types.contains(c.kind));
		final body: Null<QueryNode> = CallbackScan.bodyOf(fn.fn, seams);
		final spelled: String = returned == null ? '' : CallbackScan.textOf(source, returned);
		final alias: Null<QueryNode> = fn.unit.tree.children.find(top -> top.kind == seams.alias && top.name == spelled);
		final structure: Null<QueryNode> = alias?.children.find(c -> c.kind == seams.anon);
		if (body == null || structure == null)
			return Left('the caller $label hands callbacks on and does more than return the call\'s value');
		final exits: Array<QueryNode> = returnsOf(body, seams);
		final literals: Null<Array<QueryNode>> = valuesOf(exits, seams);
		if (literals == null) return Left('the caller $label returns its record \'$spelled\' other than as a structure value');
		if (!afterHoist(plan, exits, seams))
			return Left('the caller $label returns its record \'$spelled\' before the call or outside its block');
		final names: Array<String> = forward.handed.map(h -> h.own.slot);
		if (structure.children.concat(literals.flatMap(l -> l.children)).exists(f -> names.contains(f.name ?? '')))
			return Left('the record \'$spelled\' of the caller $label already holds a field of a callback it hands on');
		final fields: Array<Parameter> = record.fields.filter(f -> names.contains(f.name));
		final declared: Null<FixEdit> = seams.build.withStructureFields(source, structure, fields);
		if (declared == null) return Left('the grammar adds no field to \'$spelled\' in the caller $label');
		final ref: Built = switch hoistEdits(plan, record, into, reserved, seams) {
			case Left(why): return Left(why);
			case Right(local): local;
		};
		into.push(declared);
		final values: Null<Array<FieldValue>> = readsOf(ref, fields, seams.build);
		if (values == null) return Left('the grammar builds no read of the record in the caller $label');
		for (literal in literals) {
			final valued: Null<FixEdit> = seams.build.withFieldValues(source, literal, values);
			if (valued == null) return Left('the grammar adds no field to a value the caller $label returns');
			into.push(valued);
		}
		final params: Array<QueryNode> = CallbackScan.paramsOf(fn.fn, seams);
		for (cut in cutsOf(source, fn.fn, params, forward.handed.map(h -> h.param), seams)) into.push(cut);
		return Right(spelled);
	}

	/** The structure value each of `exits` returns, or null when one returns anything else. */
	private static function valuesOf(exits: Array<QueryNode>, seams: CallbackSeams): Null<Array<QueryNode>> {
		final values: Array<QueryNode> = [];
		for (exit in exits) {
			final value: Null<QueryNode> = exit.kind == seams.returnValue ? exit.children[0] : null;
			if (value == null || value.kind != seams.objectLiteral) return null;
			values.push(value);
		}
		return values;
	}

	/**
	 * Whether each of `exits` comes after the statement the call of `plan`
	 * is hoisted from, inside its block, where the record local is seen.
	 */
	private static function afterHoist(plan: CallerPlan, exits: Array<QueryNode>, seams: CallbackSeams): Bool {
		final stmt: Null<QueryNode> = CallbackScan.statementOf(plan.carrier ?? plan.site, seams);
		final block: Null<QueryNode> = stmt == null ? null : TreePath.parentOf(plan.site.unit.tree, stmt);
		if (stmt == null || block == null) return false;
		final holder: QueryNode = block;
		final end: Int = CallbackScan.spanOf(stmt).to;
		return seams.blocks.contains(holder.kind)
			&& exits.foreach(e -> TreePath.covers(holder, e.span) && CallbackScan.spanOf(e).from >= end);
	}

	/** Each of `fields` holding its read off the record `ref`, or null when the grammar builds a read not. */
	private static function readsOf(ref: Built, fields: Array<Parameter>, build: Constructs): Null<Array<FieldValue>> {
		final values: Array<FieldValue> = [];
		for (field in fields) {
			final read: Null<Built> = build.qualified(ref, field.name);
			if (read == null) return null;
			final value: Built = read;
			values.push({ name: field.name, value: value });
		}
		return values;
	}

	/**
	 * Push the edits taking the callbacks of `plans` out of each factory once: the field of every value it returns, the parameter
	 * filling it, and the argument at each call of it that builds options for no caller of the folded function.
	 */
	private static function factoryEdits(plans: Array<FactoryPlan>, edits: Map<String, Array<FixEdit>>, seams: CallbackSeams): Void {
		final done: Array<String> = [];
		for (plan in plans) {
			final fn: Callee = plan.route.factory.fn;
			if (done.contains(fn.id)) continue;
			done.push(fn.id);
			final own: Array<FactoryPlan> = plans.filter(p -> p.route.factory.fn.id == fn.id);
			final routes: Array<FactoryRoute> = own.map(p -> p.route);
			final source: String = fn.unit.source;
			final into: Array<FixEdit> = editsIn(edits, fn.unit.file);
			final removed: Array<QueryNode> = routes.flatMap(r -> r.elements).distinct();
			for (value in plan.route.factory.values)
				for (cut in cutsOf(source, value, value.children.filter(c -> c.kind == seams.objectField), removed, seams)) into.push(cut);
			for (cut in cutsOf(source, fn.fn, CallbackScan.paramsOf(fn.fn, seams), routes.map(r -> r.param), seams)) into.push(cut);
			for (user in plan.users) {
				final site: CallSite = user.site;
				final args: Array<QueryNode> = site.call.children.slice(1);
				final gone: Array<QueryNode> = args.filter(a -> own.exists(p -> p.users.exists(u -> u.handed == a)));
				for (cut in cutsOf(site.unit.source, site.call, args, gone, seams)) editsIn(edits, site.unit.file).push(cut);
			}
		}
	}

}
