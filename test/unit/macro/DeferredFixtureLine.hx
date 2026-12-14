package unit.macro;

@:peg @:schema(unit.macro.DeferredFixtureFormat) typedef DeferredFixtureLine = {

	@:tryparse
	final headers: Array<DeferredFixtureOpen>;

	final batch: DeferredFixtureDrain;

}
