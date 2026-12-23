package run;

/** What npm says of a failed call: a `code` that is stable between its versions, null for a fault of npm itself, and one line. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef NpmError = {

	@:optional
	var code: Null<String>;

	@:optional
	var summary: String;

};
