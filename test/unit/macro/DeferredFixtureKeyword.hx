package unit.macro;

enum DeferredFixtureKeyword {

	@:kw('atom')
	@:fmt(atomOperand)
	Atom(operand: DeferredFixtureAtom);

	@:kw('conditional')
	@:fmt(atomOperandWhen('Bracketed'))
	Conditional(operand: DeferredFixtureAtom);

}
