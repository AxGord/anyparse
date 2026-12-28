package anyparse.check.common.design;

import anyparse.check.Check.CrossFileEdits;
import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.RiskyArm;
import anyparse.check.Check.RiskyCrossFileEdit;
import anyparse.check.common.design.CallbackArguments.ParameterArgument;
import anyparse.check.common.design.CallbackFactory.FactoryPlan;
import anyparse.check.common.design.CallbackFactory.FactoryRoute;
import anyparse.check.common.design.CallbackFactory.FactoryUser;
import anyparse.check.common.design.CallbackFold.CallerPlan;
import anyparse.check.common.design.CallbackFold.ForwardPlan;
import anyparse.check.common.design.CallbackScan.CallCensus;
import anyparse.check.common.design.CallbackScan.CallSite;
import anyparse.check.common.design.CallbackScan.CallbackSeams;
import anyparse.check.common.design.CallbackScan.CallbackSlot;
import anyparse.check.common.design.CallbackScan.CallbackUse;
import anyparse.check.common.design.CallbackScan.Callee;
import anyparse.check.common.design.CallbackScan.Forwarded;
import anyparse.check.common.design.CallbackScan.Handoff;
import anyparse.check.common.design.CallbackScan.ParsedUnit;
import anyparse.check.common.design.CallbackScan.StoringSetter;
import anyparse.check.scan.CheckScan;
import anyparse.ds.Set;
import anyparse.query.CallGraph;
import anyparse.query.IndexScope;
import anyparse.query.ModuleScan;
import anyparse.query.RefactorSupport;
import anyparse.query.SymbolIndex;
import anyparse.query.TreePath;
import haxe.ds.Either;

using anyparse.util.Strings;

/**
 * What the rule concluded about one callee: the callbacks it never flags, why it does not fold the rest, why the fold is not
 * this run's to write (`outside`: it rewrites a file the run does not lint), the fold's edits, and the function whose fold it is
 * part of — itself, or the one its callbacks are handed on to.
 */
private typedef Verdict = {
	final streaming: Array<String>;
	final reason: Null<String>;
	final outside: Null<String>;
	final edits: Null<Array<CrossFileEdits>>;
	final root: String;
};

/** What one run judges its callees with, and the verdicts it has reached. */
private typedef Judging = {
	final graph: CallGraph;
	final bindings: CallbackArguments;
	final inRun: Set<String>;
	final indexed: Bool;
	final symbols: () -> Null<SymbolIndex>;
	final reserved: Map<String, Set<String>>;
	final verdicts: Map<String, Verdict>;
	final seams: CallbackSeams;
};

/** A place a fold rewrites: what it is, as a reason names it, and the module holding it. */
private typedef Place = { final what: String; final unit: ParsedUnit; };

/**
 * How a callee uses its callbacks: the slots it streams or lets escape, its one call of each other, the calls it hands them
 * on to (those its callers set, and those its callers only hand on into it), and why it refuses one.
 */
private typedef Uses = {
	final streaming: Array<String>;
	final handoffs: Array<Handoff>;
	final onward: Array<CallSite>;
	final passedOn: Array<CallSite>;
	final refused: Null<String>;
};

/**
 * The one answer to "which calls take a function's results back through callbacks that only store them": a call to a function
 * of the project where an argument, or a field of a structure argument, is a lambda whose whole body assigns its parameter to a
 * local of the calling function that is read after the call. The function's results leave through out-parameters; it should
 * return them. `Severity.Info`, DEFAULT OFF.
 *
 * A callback the function calls inside a loop or inside a nested function runs an unknown number of times — a stream, not a
 * result — and is never flagged.
 *
 * The fix is a cross-file `RiskyArm` arm, so it lands only through the compiler oracle and is reverted when the project does
 * not build. It folds a function only when every caller is known (static or private, every call of its name resolved to it by
 * the project's `CallGraph` and none naming it as a value, every file indexed and in the run), every caller passes each
 * folded callback as such a setter or omits it — a callback some caller binds to anything else is a real sink, stays a
 * callback and is never flagged, while the others fold — and the function calls each callback at one
 * site, at most once in one run, with one value — under a null guard one it proves side-effect-free, and the callers' locals start
 * from a value that names nothing. Then the function returns a record of its old result and each callback's value, its
 * type built through the grammar's `Constructs` and typed as the callers' locals are; each callback leaves the parameters or
 * the options type; a caller with setters reads the record from a local hoisted before the call, and a caller without reads
 * its old result off the call. A caller that only hands its own callback parameter on whole to the function is a
 * forwarder, folded with it: it loses the parameter and returns the record, when that call is its one return, it
 * declares the function's return type in the module declaring the record, and its own callers admit the fold by
 * the same rules, at every level of the chain. Options built by a factory (`CallbackFactory`) are read as the structure the
 * factory returns: the fold takes the callback out of that structure, the factory's parameter
 * and every call of it. A callback that hands its argument (each element of it, under a loop over
 * it) to a method of a local the caller declares before the call, or is a reference
 * to that method, is an accumulator: its field takes the type the function
 * declares for the callback's parameter, and the caller re-issues the same call on the field after the hoisted call —
 * under a null test, with the field admitting null, when a branch or an earlier exit may skip the function's call. Any other
 * case is reported with the reason and left as written.
 */
@:nullSafety(Strict) final class CallbackOutParam extends RuleBase implements RiskyArm implements DefaultOff {

	/** Why a run with no complete project index folds nothing. */
	public static final NO_PROJECT: String =
		'the whole project is not indexed (declared `resolutionRoots`), so its callers are not all known';

	/** Why an open member is not folded. */
	public static final OPEN_MEMBER: String = 'it is an instance method that is not private, so its callers are not all known by name';

	private static inline final RULE_ID: String = 'callback-out-param';

	/** The edit set of each callee's representative finding, by the finding's file and span. */
	private final _plans: Map<String, Array<CrossFileEdits>> = [];

	public function new() {
		super(
			RULE_ID, 'a callback that only stores its argument into a local of the caller — the function returns the value instead',
			RuleCategory.Design
		);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		_plans.clear();
		final seams: Null<CallbackSeams> = CallbackScan.seamsOf(plugin);
		final names: Set<String> = seams == null ? new Set() : CallbackScan.setterNames(files, plugin, seams);
		if (seams == null || !names.iterator().hasNext()) return [];
		final complete: Null<Array<{ file: String, source: String }>> = RefactorSupport.completeProjectSourcesOf(plugin);
		// a graph of the files naming the run's callees and every function handing their callbacks on, over the run's own
		// resolution index: bounded by those files, not the project
		final held: Array<{ file: String, source: String }> = CallbackScan.holding(overlaid(complete ?? [], files), names, plugin, seams);
		final graph: CallGraph = CallGraph.build(held, plugin, IndexScope.resolutionIndexOf(plugin));
		final inRun: Set<String> = new Set();
		for (entry in files) inRun.add(entry.file);
		final shape: CallbackSeams = seams;
		final judging: Judging = {
			graph: graph,
			bindings: new CallbackArguments(graph, plugin),
			inRun: inRun,
			indexed: complete != null,
			symbols: IndexScope.lazySymbolIndex(files, plugin),
			reserved: [],
			verdicts: [],
			seams: shape
		};
		final carriers: Map<String, String> = [];
		final reported: Set<String> = new Set();
		final out: Array<Violation> = [];
		for (site in CallbackScan.candidatesIn(graph, files, seams)) {
			final found: Array<StoringSetter> = CallbackScan.settersOf(site, graph, judging.bindings, seams);
			if (found.length == 0) continue;
			final verdict: Verdict = verdictOf(site.callee, judging);
			final kept: Array<StoringSetter> = found.filter(s -> !verdict.streaming.contains(s.slot.slot));
			if (kept.length == 0) continue;
			final root: String = verdict.root;
			final first: Bool = !reported.has(root);
			reported.add(root);
			final file: String = site.unit.file;
			final span: Span = CallbackScan.spanOf(site.call);
			final edits: Null<Array<CrossFileEdits>> = verdict.edits;
			if (first && edits != null) {
				_plans[CheckScan.spanKey(file, span)] = edits;
				carriers[root] = '${ModuleScan.classpathPath(site.unit.tree, file)}:${site.unit.source.lineOf(span.from)}';
			}
			// one finding carries the fold of the whole function and its forwarders; every other one names it rather than staying silent
			final carrier: Null<String> = first ? null : carriers[root];
			out.push({
				file: file,
				span: span,
				rule: RULE_ID,
				severity: Severity.Info,
				message: messageOf(site.callee, kept, verdict.reason),
				// what the run covers is no property of the finding, so it is said here and never in the message
				declineReason: verdict.reason ?? verdict.outside ?? (carrier == null ? null : 'folded by the fix at $carrier')
			});
		}
		return out;
	}

	/** No finding has a safe edit: a fold rewrites a function's signature and its callers, which only the oracle may confirm. */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return [];
	}

	public function riskyArmFindings(violations: Array<Violation>): Array<Violation> {
		return [];
	}

	public function riskyFix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		return [];
	}

	/** The findings that carry a fold: one per folded function, the first of its calls. */
	public function riskyCrossFileFindings(violations: Array<Violation>): Array<Violation> {
		return violations.filter(v -> planOf(v) != null);
	}

	public function riskyCrossFileFix(
		files: Array<{ file: String, source: String }>, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex
	): Array<RiskyCrossFileEdit> {
		return [ for (v in violations) {
			final slices: Null<Array<CrossFileEdits>> = planOf(v);
			if (slices != null) {
				final kept: Array<CrossFileEdits> = slices;
				{ violation: v, slices: kept };
			}
		} ];
	}

	/** The fold recorded for `v`, or null when it carries none. */
	private function planOf(v: Violation): Null<Array<CrossFileEdits>> {
		final at: Null<Span> = v.span;
		return at == null || v.declineReason != null ? null : _plans[CheckScan.spanKey(v.file, at)];
	}

	/** What the rule concludes about `callee`, judged once in a run. */
	private static function verdictOf(callee: Callee, judging: Judging): Verdict {
		final known: Null<Verdict> = judging.verdicts[callee.id];
		if (known != null) return known;
		final verdict: Verdict = judge(callee, judging);
		judging.verdicts[callee.id] = verdict;
		return verdict;
	}

	/**
	 * What the rule concludes about `callee`, from every call of it the graph holds. A callback a caller only hands on into it
	 * joins the fold when it calls that callback; a function that hands its callbacks on is judged by the function they reach.
	 * Each callback is judged on its own: one a caller binds to a real sink stays a callback, never flagged, and the rest fold.
	 */
	private static function judge(callee: Callee, judging: Judging): Verdict {
		final seams: CallbackSeams = judging.seams;
		final census: CallCensus = CallbackScan.censusOf(judging.graph, callee, seams);
		final setters: Map<QueryNode, Array<StoringSetter>> = [];
		final slots: Array<CallbackSlot> = [];
		for (site in census.sites) {
			final found: Array<StoringSetter> = CallbackScan.settersOf(site, judging.graph, judging.bindings, seams);
			setters[site.call] = found;
			for (s in found) if (!slots.exists(o -> o.slot == s.slot.slot)) slots.push(s.slot);
		}
		final passed: Array<CallbackSlot> = [];
		for (site in census.sites)
			for (slot in CallbackScan.forwardSlotsOf(site, seams))
				if (!slots.concat(passed).exists(o -> o.slot == slot.slot)) passed.push(slot);
		final bound: Array<String> = [
			for (slot in slots.concat(passed))
				if (census.sites.exists(site -> bindsSink(site, slot, setters[site.call] ?? [], judging))) slot.slot
		];
		final uses: Uses = usesIn(callee, slots.filter(s -> !bound.contains(s.slot)), passed.filter(s -> !bound.contains(s.slot)), judging);
		final streaming: Array<String> = uses.streaming.concat(bound);
		final handoffs: Array<Handoff> = uses.handoffs;
		final calleeReason: Null<String> = uses.refused;
		final via: Array<CallSite> = uses.onward.length > 0 || handoffs.length > 0 ? uses.onward : uses.passedOn;
		if (via.length > 0) return forwardedVerdict(callee, via, handoffs.length > 0, streaming, judging);
		final folded: Array<CallbackSlot> = slots.filter(s -> !streaming.contains(s.slot));
		for (h in handoffs) if (!folded.exists(s -> s.slot == h.slot.slot)) folded.push(h.slot);
		final reason: Null<String> = folded.length == 0 ? null : censusReason(callee, census, judging.indexed);
		if (folded.length == 0 || reason != null) return {
			streaming: streaming,
			reason: reason,
			outside: null,
			edits: null,
			root: callee.id
		};
		final why: Null<String> = switch plansOf(callee, census.sites, setters, folded, [callee.id], judging) {
			case Left(refused): refused;
			case Right(plans) if (calleeReason == null):
				switch CallbackFold.foldOf(callee, handoffs, plans, judging.graph, judging.reserved, seams) {
					case Left(refused): refused;
					case Right(edits): return {
						streaming: streaming,
						reason: null,
						outside: outsideReason(callee, plans, judging),
						edits: edits,
						root: callee.id
					};
				}
			case Right(_): calleeReason;
		};
		return {
			streaming: streaming,
			reason: why,
			outside: null,
			edits: null,
			root: callee.id
		};
	}

	/** How `callee` uses the callbacks its callers set (`slots`) and those its callers only hand on into it (`passed`). */
	private static function usesIn(callee: Callee, slots: Array<CallbackSlot>, passed: Array<CallbackSlot>, judging: Judging): Uses {
		final streaming: Array<String> = [];
		final handoffs: Array<Handoff> = [];
		final onward: Array<CallSite> = [];
		final passedOn: Array<CallSite> = [];
		var refused: Null<String> = null;
		for (slot in slots) switch CallbackScan.useOf(callee, slot, judging.graph, judging.symbols, judging.seams) {
			case Streaming, Escapes:
				streaming.push(slot.slot);
			case Refused(why):
				if (refused == null) refused = why;
			case Handed(handoff):
				handoffs.push(handoff);
			case Forwards(target, _):
				onward.push(target);
		}
		for (slot in passed) switch CallbackScan.useOf(callee, slot, judging.graph, judging.symbols, judging.seams) {
			case Handed(handoff):
				handoffs.push(handoff);
			case Forwards(target, _):
				passedOn.push(target);
			case _:
		}
		return {
			streaming: streaming,
			handoffs: handoffs,
			onward: onward,
			passedOn: passedOn,
			refused: refused
		};
	}

	/**
	 * The verdict on `callee`, which hands callbacks on to the calls of `via`: the verdict on the function they reach, whose fold
	 * rewrites `callee` too, unless it also calls a callback itself or hands them on to more than one call.
	 */
	private static function forwardedVerdict(
		callee: Callee, via: Array<CallSite>, calls: Bool, streaming: Array<String>, judging: Judging
	): Verdict {
		final target: CallSite = via[0];
		final reason: Null<String> = if (calls)
			'it calls one callback and hands another on'
		else if (via.exists(t -> t.call != target.call))
			'it hands its callbacks on to more than one call'
		else
			null;
		if (reason != null) return {
			streaming: streaming,
			reason: reason,
			outside: null,
			edits: null,
			root: callee.id
		};
		final reached: Verdict = verdictOf(target.callee, judging);
		return {
			streaming: streaming,
			reason: reached.reason,
			outside: reached.outside,
			edits: reached.edits,
			root: reached.root
		};
	}

	/** Why the callers of `callee` are not all known, or null. */
	private static function censusReason(callee: Callee, census: CallCensus, indexed: Bool): Null<String> {
		return if (!indexed)
			NO_PROJECT
		else if (!callee.known)
			OPEN_MEMBER
		else if (census.unknown.length > 0)
			'a call of it the call graph cannot resolve may hide at ${census.unknown[0]}'
		else
			null;
	}

	/**
	 * The plan of every caller of `callee` for the fold of `slots`, or why a caller keeps it from being written. A caller that
	 * hands its own callback parameters on is planned in turn with its callers; `chain` holds the functions already on the way.
	 */
	private static function plansOf(
		callee: Callee, sites: Array<CallSite>, setters: Map<QueryNode, Array<StoringSetter>>, slots: Array<CallbackSlot>,
		chain: Array<String>, judging: Judging
	): Either<String, Array<CallerPlan>> {
		final seams: CallbackSeams = judging.seams;
		final plans: Array<CallerPlan> = [];
		for (site in sites) {
			final label: String = CallbackScan.callerOf(site, seams);
			if (site.unit.file == callee.unit.file && TreePath.covers(callee.fn, site.call.span)) return Left('it calls itself');
			// a setter for a slot this fold leaves alone stays at the call: the function still takes that callback
			final mine: Array<StoringSetter> = (setters[site.call] ?? []).filter(s -> slots.exists(o -> o.slot == s.slot.slot));
			final handed: Array<Forwarded> = [];
			for (slot in slots) {
				final on: Null<Forwarded> = CallbackScan.forwardedOf(site, slot, seams);
				final why: Null<String> = on == null ? argumentReason(site, slot, mine, label, judging) : null;
				if (why != null) return Left(why);
				if (on != null) handed.push(on);
			}
			// a call whose value leaves through the call around its lambda is hoisted with that call
			final carrier: Null<CallSite> = mine.length == 0 && handed.length == 0
				? null : CallbackScan.carrierOf(judging.graph, site, seams);
			final hoist: Null<String> = mine.length == 0 ? null : hoistReason(carrier ?? site, mine, label, seams);
			if (hoist != null) return Left(hoist);
			final factories: Array<FactoryPlan> = switch factoriesOf(site, sites, slots, judging) {
				case Left(why): return Left(why);
				case Right(found): found;
			};
			final forward: Either<String, Null<ForwardPlan>> = handed.length == 0 ? Right(null) : forwardOf(site, handed, chain, judging);
			switch forward {
				case Left(why):
					return Left(why);
				case Right(up):
					plans.push({
						site: site,
						setters: mine,
						forward: up,
						carrier: carrier,
						factories: factories
					});
			}
		}
		return Right(plans);
	}

	/**
	 * The plan of the function holding `site`'s call, which hands `handed` on, with its callers; or why it is not folded with the
	 * function it hands them to. It must hand each on under the name the function gives it, and use it for nothing else.
	 */
	private static function forwardOf(
		site: CallSite, handed: Array<Forwarded>, chain: Array<String>, judging: Judging
	): Either<String, Null<ForwardPlan>> {
		final seams: CallbackSeams = judging.seams;
		final label: String = CallbackScan.callerOf(site, seams);
		final name: String = handed[0].slot.slot;
		final found: Null<Callee> = CallbackScan.forwarderOf(judging.graph, site, seams);
		if (found == null) return Left('the caller $label forwards \'$name\' from a function the call graph does not know');
		final fn: Callee = found;
		if (chain.contains(fn.id)) return Left('it calls itself');
		for (h in handed) {
			final slot: String = h.slot.slot;
			if (h.own.slot != slot) return Left('the caller $label forwards \'$slot\' as its parameter \'${h.own.slot}\'');
			final only: Bool = switch CallbackScan.useOf(fn, h.own, judging.graph, judging.symbols, seams) {
				case Forwards(target, _): CallbackScan.spanOf(target.call).from == CallbackScan.spanOf(site.call).from;
				case _: false;
			};
			// a hand-on the function it reaches does not take back as a result, or a second use: the old report-only reason
			if (!only) return Left('the caller $label forwards \'$slot\'');
		}
		final census: CallCensus = CallbackScan.censusOf(judging.graph, fn, seams);
		final why: Null<String> = censusReason(fn, census, judging.indexed);
		if (why != null) return Left('the caller $label forwards \'$name\', and $why');
		final setters: Map<QueryNode, Array<StoringSetter>> = [
			for (s in census.sites) s.call => CallbackScan.settersOf(s, judging.graph, judging.bindings, seams)
		];
		return switch plansOf(fn, census.sites, setters, handed.map(h -> h.own), chain.concat([fn.id]), judging) {
			case Left(refused): Left(refused);
			case Right(plans): Right({ fn: fn, handed: handed, plans: plans });
		};
	}

	/** Why what `site` passes for `slot` keeps the fold from being written: anything but a clean setter, or the callback omitted. */
	private static function argumentReason(
		site: CallSite, slot: CallbackSlot, mine: Array<StoringSetter>, label: String, judging: Judging
	): Null<String> {
		final seams: CallbackSeams = judging.seams;
		final other: String = 'the caller $label passes \'${slot.slot}\' as something other than a setter of a local';
		return switch CallbackFactory.passingOf(site, slot, judging.graph, judging.bindings, seams) {
			case Omitted: null;
			case Bound: other;
			case Opaque(shape):
				final place: String = CallbackScan.placeOf(judging.graph, site.unit.file, site.call.span);
				'the caller $label passes the options at $place as $shape';
			case Given(passed):
				final setter: Null<StoringSetter> = mine.find(s -> s.element == passed.element);
				final foreign: String = handsOn(site, passed.value, seams) ? 'the caller $label forwards \'${slot.slot}\'' : other;
				setter == null ? foreign : setterReason(site, setter, label, seams);
		};
	}

	/** Why the call of `site` cannot be hoisted into a local the setters' reads see, or null. */
	private static function hoistReason(site: CallSite, mine: Array<StoringSetter>, label: String, seams: CallbackSeams): Null<String> {
		final stmt: Null<QueryNode> = CallbackScan.statementOf(site, seams);
		final block: Null<QueryNode> = stmt == null ? null : TreePath.parentOf(site.unit.tree, stmt);
		final inBlock: Bool = block != null && seams.blocks.contains(block.kind);
		if (block == null || !inBlock)
			return CallbackScan.lambdaOf(site, seams) == null
				? 'the call in the caller $label is part of a larger expression'
				: 'the call in the caller $label is the body of a lambda whose result no call around it returns';
		final end: Int = CallbackScan.spanOf(site.call).to;
		for (s in mine) for (read in s.reads) {
			if (!TreePath.covers(block, read.span)) return 'the caller $label reads \'${s.local}\' outside the block of the call';
			if (CallbackScan.spanOf(read).from < end) return 'the caller $label reads \'${s.local}\' inside the call around the lambda';
		}
		return CallbackScan.recordLocalOf(site, [], seams) == null
			? 'the caller $label already uses every name the record could take' : null;
	}

	/** The project's sources with the run's own over them, by path. */
	private static function overlaid(
		project: Array<{ file: String, source: String }>, files: Array<{ file: String, source: String }>
	): Array<SourceEntry> {
		final sources: Map<String, String> = [];
		for (entry in project) sources[entry.file] = entry.source;
		for (entry in files) sources[entry.file] = entry.source;
		return CheckScan.sortedByPath([ for (file => source in sources) { file: file, source: source } ]);
	}

	/** The finding's text: the function, its storing callbacks, and the reason the fold is not written. */
	private static function messageOf(callee: Callee, setters: Array<StoringSetter>, reason: Null<String>): String {
		final names: String = setters.map(s -> '\'${s.slot.slot}\'').join(', ');
		final text: String = '\'${callee.ownerName}.${callee.name}\' hands results back through callbacks that only store them '
			+ '($names) — let it return them';
		return reason == null ? text : '$text; report-only: $reason';
	}

	/** Whether a try holds `site`'s call, so a throw in the callee after it ran a callback is caught where the caller goes on. */
	private static function caught(site: CallSite, seams: CallbackSeams): Bool {
		final path: Null<Array<QueryNode>> = TreePath.pathTo(site.unit.tree, site.call);
		return path != null && path.exists(n -> seams.tries.contains(n.kind));
	}

	/** Why the setter `setter` of `site` keeps the fold from being written, or null. */
	private static function setterReason(site: CallSite, setter: StoringSetter, label: String, seams: CallbackSeams): Null<String> {
		final local: String = setter.local;
		return if (setter.pushed != null && caught(site, seams))
			'the caller $label calls it inside a try, where a throw after the callback ran would drop what it handed to \'$local\''
		else if (setter.clean)
			null
		else if (setter.pushed != null)
			'the caller $label uses \'$local\' in the statement of the call, or in a closure or as a value before it'
		else
			'the caller $label also reads or writes \'$local\' away from the call';
	}

	/**
	 * Whether `site` binds `slot` to a real sink: it passes a value that is none of its setters (`found`) and no callback
	 * parameter of its own handed on, so the callee's call of it does more than hand a result back to a local.
	 */
	private static function bindsSink(site: CallSite, slot: CallbackSlot, found: Array<StoringSetter>, judging: Judging): Bool {
		return switch CallbackFactory.passingOf(site, slot, judging.graph, judging.bindings, judging.seams) {
			case Omitted, Opaque(_): false;
			case Bound: true;
			case Given(passed):
				!found.exists(s -> s.element == passed.element) && !handsOn(site, passed.value, judging.seams);
		};
	}

	/** Whether `value`, passed at `site`, is a parameter of a function holding the call. */
	private static function handsOn(site: CallSite, value: QueryNode, seams: CallbackSeams): Bool {
		return value.kind == seams.ident && CallbackScan.declaresParam(site, value.name, seams);
	}

	/**
	 * What the fold of `slots` takes out of the factories building the options `site`'s call passes, `sites` being every call of
	 * the folded function; or why a factory keeps it from being written: its own callers are not all known, or one that builds
	 * options for none of `sites` hands it a callback that does something.
	 */
	private static function factoriesOf(
		site: CallSite, sites: Array<CallSite>, slots: Array<CallbackSlot>, judging: Judging
	): Either<String, Array<FactoryPlan>> {
		final seams: CallbackSeams = judging.seams;
		final graph: CallGraph = judging.graph;
		final plans: Array<FactoryPlan> = [];
		for (slot in slots) switch CallbackFactory.routeOf(site, slot, graph, seams) {
			case Left(_):
			case Right(route):
				final label: String = CallbackFactory.labelOf(route.factory);
				final census: CallCensus = CallbackScan.censusOf(graph, route.factory.fn, seams);
				final why: Null<String> = censusReason(route.factory.fn, census, judging.indexed);
				if (why != null) return Left('\'$label\' builds the options of the caller ${CallbackScan.callerOf(site, seams)}, and $why');
				final users: Array<FactoryUser> = [];
				final others: Array<CallSite> = census.sites.filter(u -> !sites.exists(o -> o.call.children[slot.index + 1] == u.call));
				for (other in others) switch userOf(other, route, label, sites, judging) {
					case Left(refused):
						return Left(refused);
					case Right(found):
						users.push(found);
				}
				plans.push({ route: route, users: users });
		}
		return Right(plans);
	}

	/**
	 * What the fold takes out of the call `user` of the factory of `route`, which builds options for none of `sites`; or why that call
	 * keeps the parameter in place.
	 */
	private static function userOf(
		user: CallSite, route: FactoryRoute, factory: String, sites: Array<CallSite>, judging: Judging
	): Either<String, FactoryUser> {
		final seams: CallbackSeams = judging.seams;
		final label: String = CallbackScan.callerOf(user, seams);
		final param: Null<String> = route.param.name;
		final handed: ParameterArgument = judging.bindings.at(user, route.index);
		final arg: Null<QueryNode> = switch handed {
			case Filled(argument): argument;
			case Unfilled, Unproved: null;
		};
		final reason: Null<String> = if (handed.match(Unproved))
			'the caller $label calls \'$factory\', and which argument fills \'$param\' there is not known'
		else if (arg != null && !CallbackLambda.isIdle(arg, seams))
			'the caller $label hands \'$param\' to \'$factory\' for options no call of the function takes there'
		else if (sites.exists(s ->
			s.unit.file == user.unit.file && TreePath.covers((CallbackScan.carrierOf(judging.graph, s, seams) ?? s).call, user.call.span)
		))
			'the caller $label calls \'$factory\' inside a call the fold rewrites'
		else
			null;
		return reason == null ? Right({ site: user, handed: arg }) : Left(reason);
	}

	/** Why the fold of `callee` under `plans` is not this run's to write: the first place it rewrites in a file not linted, or null. */
	private static function outsideReason(callee: Callee, plans: Array<CallerPlan>, judging: Judging): Null<String> {
		final beyond: Null<Place> = rewrittenBy(callee, plans, judging.seams).find(place -> !judging.inRun.has(place.unit.file));
		return beyond == null
			? null : '${beyond.what} in ${ModuleScan.classpathPath(beyond.unit.tree, beyond.unit.file)} is outside the lint run';
	}

	/**
	 * Every place the fold of `callee` under `plans` rewrites: its callers, the factories of their options with the calls of those,
	 * and itself.
	 */
	private static function rewrittenBy(callee: Callee, plans: Array<CallerPlan>, seams: CallbackSeams): Array<Place> {
		final out: Array<Place> = [];
		for (plan in plans) {
			out.push({ what: 'the caller ${CallbackScan.callerOf(plan.site, seams)}', unit: plan.site.unit });
			for (built in plan.factories) {
				final factory: String = CallbackFactory.labelOf(built.route.factory);
				for (user in built.users)
					out.push({ what: 'the caller ${CallbackScan.callerOf(user.site, seams)} of \'$factory\'', unit: user.site.unit });
				out.push({ what: 'the factory \'$factory\'', unit: built.route.factory.fn.unit });
			}
			final forward: Null<ForwardPlan> = plan.forward;
			if (forward != null) for (place in rewrittenBy(forward.fn, forward.plans, seams)) out.push(place);
		}
		out.push({ what: 'the function \'${callee.ownerName}.${callee.name}\'', unit: callee.unit });
		return out;
	}

}
