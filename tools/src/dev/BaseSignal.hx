package dev;

/**
 * Where the run that makes a base's snapshot says it is complete or
 * will never come (`BaseSnapshot.leave`), and how long a battery waits for it.
 */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef BaseSignal = {

	/** The file whose appearance is the signal, as a full path. */
	var file: String;

	/** When the wait ends, in milliseconds since the epoch: one moment for every row of the run, so no row waits the bound again. */
	var by: Float;

}
