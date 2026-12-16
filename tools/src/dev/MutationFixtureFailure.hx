package dev;

/** A qualified fixture name and its reported assertion diagnostics, in order. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws
typedef MutationFixtureFailure = { var name: String; var diagnostics: Array<String>; };
