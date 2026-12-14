package unit.macro;

@:defer('unit.macro.DeferredFixtureProjection.atom') enum DeferredFixtureAtom {

	@:lead('[')
	@:trail(']')
	Bracketed(name: DeferredFixtureName);

	@:lit('?')
	Other;

	@:postfix('!')
	Tail(operand: DeferredFixtureAtom);

	@:infix('+', 1)
	Combined(left: DeferredFixtureAtom, right: DeferredFixtureAtom);

}
