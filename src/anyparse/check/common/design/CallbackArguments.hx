package anyparse.check.common.design;

import anyparse.check.common.design.CallbackScan.CallSite;
import anyparse.check.common.design.threads.ArgumentValues;
import anyparse.check.common.design.threads.FunctionTrees;
import anyparse.check.scan.CheckScan;
import anyparse.query.CallGraph;
import anyparse.query.CondRegionScan;

using anyparse.util.Arrays;

/** What a call hands one parameter of the function it names. */
enum ParameterArgument {

	Filled(argument: QueryNode);
	Unfilled;

	/** Which argument fills the parameter is not known. */
	Unproved;

}

/**
 * The one answer to "which argument of a call fills this parameter of the function it names", over one run's graph: the
 * argument every way the call may bind (`ArgumentValues.runsOf`) hands the parameter, unfilled when every way leaves it out,
 * and not known when the call holds a conditional region, which may hold any number of arguments.
 */
@:nullSafety(Strict) final class CallbackArguments {

	private final _graph: CallGraph;
	private final _values: ArgumentValues;
	private final _shape: RefShape;

	public function new(graph: CallGraph, plugin: GrammarPlugin) {
		_graph = graph;
		_values = new ArgumentValues(graph, new FunctionTrees(graph, plugin), plugin);
		_shape = plugin.refShape();
	}

	/** What the call of `site` hands the parameter at `param` of its callee. */
	public function at(site: CallSite, param: Int): ParameterArgument {
		if (CondRegionScan.holdsConditionalRegion(site.call, _shape)) return Unproved;
		final call: String = CheckScan.spanKey(site.unit.file, CallbackScan.spanOf(site.call));
		final edge: Null<CallEdge> = _graph.inEdges(site.callee.id).find(e -> {
			final span: Null<Span> = e.span;
			span != null && CheckScan.spanKey(e.file, span) == call;
		});
		final runs: Null<Array<Array<Int>>> = edge == null ? null : _values.runsOf(edge);
		return switch (runs ?? []).map(run -> run.indexOf(param)).distinct() {
			case [-1]: Unfilled;
			case [bound]: Filled(site.call.children[bound + 1]);
			case _: Unproved;
		};
	}

}
