package anyparse.check.common.design;

import anyparse.check.Check.CrossFileEdits;
import anyparse.check.Check.DefaultOff;
import anyparse.check.Check.RiskyArm;
import anyparse.check.Check.RiskyCrossFileEdit;
import anyparse.check.common.design.CallbackFold.CallerPlan;
import anyparse.check.common.design.CallbackScan.CallCensus;
import anyparse.check.common.design.CallbackScan.CallSite;
import anyparse.check.common.design.CallbackScan.CallbackSeams;
import anyparse.check.common.design.CallbackScan.CallbackSlot;
import anyparse.check.common.design.CallbackScan.CallbackUse;
import anyparse.check.common.design.CallbackScan.Callee;
import anyparse.check.common.design.CallbackScan.Handoff;
import anyparse.check.common.design.CallbackScan.StoringSetter;
import anyparse.check.scan.CheckScan;
import anyparse.ds.Set;
import anyparse.query.CallGraph;
import anyparse.query.IndexScope;
import anyparse.query.ModuleScan;
import anyparse.query.RefactorSupport;
import anyparse.query.SymbolIndex;
import anyparse.query.TreePath;
import anyparse.util.Compare;
import haxe.ds.Either;

using anyparse.util.Strings;

/** What the rule concluded about one callee: the callbacks it never flags, why it does not fold the rest, or the fold's edits. */
private typedef Verdict = { final streaming: Array<String>; final reason: Null<String>; final edits: Null<Array<CrossFileEdits>>; };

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
 * callback as such a setter or omits it, and the function calls each callback at one
 * site, at most once in one run, with one value — under a null guard one it proves side-effect-free, and the callers' locals start
 * from a value that names nothing. Then the function returns a record of its old result and each callback's value, its
 * type built through the grammar's `Constructs` and typed as the callers' locals are; each callback leaves the parameters or
 * the options type; a caller with setters reads the record from a local hoisted before the call, and a caller without reads
 * its old result off the call. Any other case is reported with the reason and left as written.
 */
@:nullSafety(Strict)
final class CallbackOutParam extends RuleBase implements RiskyArm implements DefaultOff {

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
		// a graph of the files naming the run's callees, over the run's own resolution index: bounded by those files, not the project
		final held: Array<{ file: String, source: String }> = CallbackScan.naming(overlaid(complete ?? [], files), names, plugin);
		final graph: CallGraph = CallGraph.build(held, plugin, IndexScope.resolutionIndexOf(plugin));
		final inRun: Set<String> = new Set();
		for (entry in files) inRun.add(entry.file);
		final symbols: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex(files, plugin);
		final reserved: Map<String, Set<String>> = [];
		final verdicts: Map<String, Verdict> = [];
		final carriers: Map<String, String> = [];
		final out: Array<Violation> = [];
		for (site in CallbackScan.candidatesIn(graph, files, seams)) {
			final found: Array<StoringSetter> = CallbackScan.settersOf(site, seams);
			final id: String = site.callee.id;
			final first: Bool = !verdicts.exists(id);
			final verdict: Verdict = verdicts[id] ?? judge(site.callee, graph, inRun, complete != null, symbols, reserved, seams);
			verdicts[id] = verdict;
			final kept: Array<StoringSetter> = found.filter(s -> !verdict.streaming.contains(s.slot.slot));
			if (kept.length == 0) continue;
			final file: String = site.unit.file;
			final span: Span = CallbackScan.spanOf(site.call);
			final edits: Null<Array<CrossFileEdits>> = verdict.edits;
			if (first && edits != null) {
				_plans[CheckScan.spanKey(file, span)] = edits;
				carriers[id] = '${ModuleScan.classpathPath(site.unit.tree, file)}:${site.unit.source.lineOf(span.from)}';
			}
			// one finding carries the fold of the whole function; every other one names it rather than staying silent
			final carrier: Null<String> = first ? null : carriers[id];
			out.push({
				file: file,
				span: span,
				rule: RULE_ID,
				severity: Severity.Info,
				message: messageOf(site.callee, kept, verdict.reason),
				declineReason: verdict.reason ?? (carrier == null ? null : 'folded by the fix at $carrier')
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

	/** What the rule concludes about `callee`, from every call of it the graph holds. */
	private static function judge(
		callee: Callee, graph: CallGraph, inRun: Set<String>, indexed: Bool, symbols: () -> Null<SymbolIndex>,
		reserved: Map<String, Set<String>>, seams: CallbackSeams
	): Verdict {
		final census: CallCensus = CallbackScan.censusOf(graph, callee, seams);
		final setters: Map<QueryNode, Array<StoringSetter>> = [];
		final slots: Array<CallbackSlot> = [];
		for (site in census.sites) {
			final found: Array<StoringSetter> = CallbackScan.settersOf(site, seams);
			setters[site.call] = found;
			for (s in found) if (!slots.exists(o -> o.slot == s.slot.slot)) slots.push(s.slot);
		}
		final streaming: Array<String> = [];
		final handoffs: Array<Handoff> = [];
		var calleeReason: Null<String> = null;
		for (slot in slots) switch CallbackScan.useOf(callee, slot, graph, symbols, seams) {
			case Streaming, Escapes:
				streaming.push(slot.slot);
			case Refused(why):
				if (calleeReason == null) calleeReason = why;
			case Handed(handoff):
				handoffs.push(handoff);
		}
		final folded: Array<CallbackSlot> = slots.filter(s -> !streaming.contains(s.slot));
		final reason: Null<String> = if (folded.length == 0)
			null
		else if (!indexed)
			NO_PROJECT
		else if (!callee.known)
			OPEN_MEMBER
		else if (census.unknown.length > 0)
			'a call of it the call graph cannot resolve may hide at ${census.unknown[0]}'
		else
			callersReason(callee, census.sites, setters, folded, inRun, seams) ?? calleeReason;
		if (folded.length == 0 || reason != null) return { streaming: streaming, reason: reason, edits: null };
		final plans: Array<CallerPlan> = [ for (site in census.sites) { site: site, setters: setters[site.call] ?? [] } ];
		return switch CallbackFold.foldOf(callee, handoffs, plans, graph, reserved, seams) {
			case Left(why): { streaming: streaming, reason: why, edits: null };
			case Right(edits): { streaming: streaming, reason: null, edits: edits };
		};
	}

	/** Why a caller of `callee` keeps the fold from being written, or null when every one admits it. */
	private static function callersReason(
		callee: Callee, sites: Array<CallSite>, setters: Map<QueryNode, Array<StoringSetter>>, slots: Array<CallbackSlot>,
		inRun: Set<String>, seams: CallbackSeams
	): Null<String> {
		for (site in sites) {
			final label: String = CallbackScan.callerOf(site, seams);
			final file: String = site.unit.file;
			if (file == callee.unit.file && TreePath.covers(callee.fn, site.call.span)) return 'it calls itself';
			if (!inRun.has(file)) return 'the caller $label in ${ModuleScan.classpathPath(site.unit.tree, file)} is outside the lint run';
			final mine: Array<StoringSetter> = setters[site.call] ?? [];
			for (slot in slots) {
				final why: Null<String> = argumentReason(site, slot, mine, label, seams);
				if (why != null) return why;
			}
			final hoist: Null<String> = mine.length == 0 ? null : hoistReason(site, mine, label, seams);
			if (hoist != null) return hoist;
		}
		return null;
	}

	/** Why what `site` passes for `slot` keeps the fold from being written: anything but a clean setter, or the callback omitted. */
	private static function argumentReason(
		site: CallSite, slot: CallbackSlot, mine: Array<StoringSetter>, label: String, seams: CallbackSeams
	): Null<String> {
		final arg: Null<QueryNode> = CallbackScan.argumentOf(site.call, slot, seams);
		if (arg == null) return null;
		if (slot.field && arg.kind != seams.objectField) return 'the caller $label passes the options as a value';
		final setter: Null<StoringSetter> = mine.find(s -> s.element == arg);
		if (setter != null) return setter.clean ? null : 'the caller $label also reads or writes \'${setter.local}\' away from the call';
		final value: Null<QueryNode> = slot.field ? arg.children[0] : arg;
		return value != null && value.kind == seams.ident && CallbackScan.declaresParam(site, value.name, seams)
			? 'the caller $label forwards \'${slot.slot}\''
			: 'the caller $label passes \'${slot.slot}\' as something other than a setter of a local';
	}

	/** Why the call of `site` cannot be hoisted into a local the setters' reads see, or null. */
	private static function hoistReason(site: CallSite, mine: Array<StoringSetter>, label: String, seams: CallbackSeams): Null<String> {
		final stmt: Null<QueryNode> = CallbackScan.statementOf(site, seams);
		final block: Null<QueryNode> = stmt == null ? null : TreePath.parentOf(site.unit.tree, stmt);
		final inBlock: Bool = block != null && seams.blocks.contains(block.kind);
		if (block == null || !inBlock) return 'the call in the caller $label is part of a larger expression';
		for (s in mine)
			for (read in s.reads)
				if (!TreePath.covers(block, read.span)) return 'the caller $label reads \'${s.local}\' outside the block of the call';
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
		final paths: Array<String> = [ for (file in sources.keys()) file ];
		paths.sort(Compare.compareString);
		return [ for (file in paths) { file: file, source: sources[file] ?? '' } ];
	}

	/** The finding's text: the function, its storing callbacks, and the reason the fold is not written. */
	private static function messageOf(callee: Callee, setters: Array<StoringSetter>, reason: Null<String>): String {
		final names: String = setters.map(s -> '\'${s.slot.slot}\'').join(', ');
		final text: String = '\'${callee.ownerName}.${callee.name}\' hands results back through callbacks that only store them '
			+ '($names) — let it return them';
		return reason == null ? text : '$text; report-only: $reason';
	}

}
