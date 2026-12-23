package run;

/** The document `npm --json` prints for a failed call. Parsed by the macro-generated `NpmAnswerParser`. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef NpmAnswer = {

	@:optional
	var error: NpmError;

};
