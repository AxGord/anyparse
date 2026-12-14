package unit.macro;

@:defer('unit.macro.DeferredFixtureProjection.other') typedef DeferredFixtureOther = {

	@:lead('[')
	@:trail(']')
	final name: DeferredFixtureName;

}
