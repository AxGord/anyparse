package dev;

/** The YAML flow list `[ a, "b, c" ]` the queue tools write for the `touches` and `after` of a line. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws enum QueueFlowList {

	@:lead('[')
	@:trail(']')
	@:sep(',')
	Items(items: Array<QueueFlowItem>);

}
