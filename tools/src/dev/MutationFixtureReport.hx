package dev;

/** The one answer to "what fixture results did the test runner actually report for a mutation log?" */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef MutationFixtureReport = { var runs: Array<MutationFixtureRun>; };
