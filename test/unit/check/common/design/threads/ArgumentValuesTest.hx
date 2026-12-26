package unit.check.common.design.threads;

import anyparse.check.common.design.threads.ArgumentValues;
import anyparse.check.common.design.threads.FunctionTrees;
import anyparse.query.CallGraph;
import anyparse.query.GrammarPlugin;

using Lambda;

/** Which sites `ArgumentValues` answers the binding of a call's arguments for. */
@:nullSafety(Strict) final class ArgumentValuesTest extends Test {

	/** A method, its override, and a function that calls it through the supertype and hands it on bound to its argument. */
	private static final SOURCES: Array<{ file: String, source: String }> = [
		{ file: 'B.hx', source: 'class B { public function new() {} public function save(on:Bool):Void {} }' },
		{ file: 'S.hx', source: 'class S extends B { override public function save(on:Bool):Void {} }' },
		{
			file: 'A.hx',
			source: 'class A { static function main():Void { final b:B = new S(); b.save(false); final later = b.save.bind(true); } }'
		}
	];

	/**
	 * A call binds its arguments in the method it names and in each override it may run. A method handed on bound to its
	 * arguments is called later, and a call an inlined body made is written in the names of that body: neither binds any here.
	 */
	@:pin('control')
	@:killer('M-TS-SITE-KIND-UNREAD')
	public function testOnlyACallMadeWhereItIsWrittenBindsItsArguments(): Void {
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final graph: CallGraph = CallGraph.build(SOURCES, plugin);
		final values: ArgumentValues = new ArgumentValues(graph, new FunctionTrees(graph, plugin), plugin);
		final runs: Map<String, Null<Array<Array<Int>>>> = [
			for (edge in graph.outEdges('A.main')) if (edge.to.endsWith('.save')) '${edge.kind.label()} ${edge.to}' => values.runsOf(edge)
		];
		Assert.same([[0]], runs['call B.save']);
		Assert.same([[0]], runs['virtual S.save']);
		Assert.isTrue(runs.exists('ref B.save'));
		Assert.isNull(runs['ref B.save']);
		final called: Null<CallEdge> = graph.outEdges('A.main').find(e -> e.kind == Call && e.to == 'B.save');
		Assert.notNull(called);
		if (called == null) return;
		final inlined: CallEdge = {
			from: called.from,
			to: called.to,
			kind: called.kind,
			via: called.via,
			file: called.file,
			span: called.span,
			dispatchType: called.dispatchType,
			receiverField: called.receiverField,
			spliced: { sites: null, origin: null }
		};
		Assert.isNull(values.runsOf(inlined));
	}

}
