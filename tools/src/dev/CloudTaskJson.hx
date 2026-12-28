package dev;

/** The task a cloud session adds to its own queue: the shape the queue tools take, with the gate that ends the run before the land. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef CloudTaskJson = {

	var id: String;
	var status: String;
	var difficulty: Int;
	var kind: String;
	var priority: String;

	@:key('human_gate')
	var humanGate: String;

	var touches: Array<String>;

	@:optional
	var owner: String;

	var text: String;

};
