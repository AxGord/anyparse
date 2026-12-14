package unit.macro;

@:peg @:schema(unit.macro.DeferredFixtureFormat) enum DeferredFixtureRoot {

	@:lead(':')
	Direct(line: DeferredFixtureLine);

	@:lead('&')
	Keyword(line: DeferredFixtureKeywordLine);

	@:lead('+')
	@:trail('!')
	ReplayTrial(line: DeferredFixtureLine);

	@:lead('+')
	Replay(line: DeferredFixtureLine);

	@:lead('=')
	@:trail('!')
	OtherTrial(line: DeferredFixtureOtherLine);

	@:lead('=')
	OtherFallback(line: DeferredFixtureLine);

	@:lead('@')
	Retained(line: DeferredFixtureOtherLine);

	@:lead('~')
	@:trail('!')
	DiscardTrial(line: DeferredFixtureLine);

	@:lead('~')
	DiscardFallback(rest: DeferredFixtureRest);

	@:lead('^')
	@:trail('!')
	EnqueueTrial(header: DeferredFixtureOpen);

	@:lead('^')
	EnqueueFallback(line: DeferredFixturePlainLine);

}
