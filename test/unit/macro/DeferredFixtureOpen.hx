package unit.macro;

@:memo @:defer('unit.macro.DeferredFixtureProjection.normal') typedef DeferredFixtureOpen = {

	@:lead('[')
	@:trail(']')
	final name: DeferredFixtureName;

}
