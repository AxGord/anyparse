package dev;

/** Summary and red fixtures from one completed utest run. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef MutationFixtureRun = {
	var executed: Int;
	var assertions: Int;
	var successes: Int;
	var failures: Int;
	var errors: Int;
	var warnings: Int;
	var ok: Bool;
	var noTests: Bool;
	var fixtures: Array<MutationFixtureFailure>;
};
