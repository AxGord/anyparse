package unit.check.common.design;

import anyparse.check.common.design.CallbackScan;
import anyparse.ds.Set;
import anyparse.query.GrammarPlugin;

/** Which files of a project the graph of a `callback-out-param` run holds once a function builds the options of a call. */
@:nullSafety(Strict) final class CallbackFactoryTest extends Test {

	/** The options type, the function taking them, a factory, and the files naming one of them or a neighbour of theirs only. */
	private static final PROJECT: Array<{ file: String, source: String }> = [
		{ file: 'Box.hx', source: 'typedef Box = {final lid:Int->Void;}' },
		{ file: 'Id.hx', source: 'class Id { static final id:Int = 0; }' },
		{ file: 'Job.hx', source: 'typedef Job = {final id:Int; final counted:Int->Void;}' },
		{ file: 'Lib.hx', source: 'class Lib { public static function run(job:Job):Int { return job.id; } }' },
		{
			file: 'Made.hx',
			source: 'class Made { public static function make(id:Int, whole:Int->Void):Job { return {id: id, counted: whole}; } '
				+ 'static function boxed(cover:Int->Void):Box { return {lid: cover}; } static function again(whole:Int->Void):Void {'
				+ ' final job:Job = make(9, whole); } static function go():Void { Lib.run(make(3, null)); } }'
		},
		{ file: 'Probe.hx', source: 'class Probe { static function look():Void { final jobs = [zed, Made.make(4, null)]; } }' },
		{ file: 'Quiet.hx', source: 'class Quiet { static function rest():Void { wrap(Lib.run(null)); } }' },
		{ file: 'Wrap.hx', source: 'class Wrap { static function wrap(status:Int):Void {} }' },
		{ file: 'Zed.hx', source: 'class Zed { static final zed:Job = null; }' }
	];

	/**
	 * A factory named by a run, or filling a field the run names, holds the files declaring its field's type, calling it, and
	 * calling the function its value is passed to; a neighbour that only shares a file, a list or a field filled with
	 * something else with one stays out.
	 */
	@:pin('control')
	@:killer('M-COP-FACTORY-UNHELD')
	public function testTheGraphHoldsWhatAFactoryTiesTogether(): Void {
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		final found: Null<CallbackSeams> = CallbackScan.seamsOf(plugin);
		Assert.notNull(found);
		if (found == null) return;
		final seams: CallbackSeams = found;
		for (name in ['make', 'counted']) {
			final names: Set<String> = new Set();
			names.add(name);
			Assert.same(
				['Job.hx', 'Lib.hx', 'Made.hx', 'Probe.hx', 'Quiet.hx'],
				CallbackScan.holding(PROJECT, names, plugin, seams).map(entry -> entry.file), name
			);
		}
	}

}
