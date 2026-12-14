package unit.macro;

@:peg @:schema(unit.macro.DeferredFixtureFormat)
typedef DeferredFixtureStrictLine = { final header: DeferredFixtureOpen; final batch: DeferredFixtureStrictDrain; }
