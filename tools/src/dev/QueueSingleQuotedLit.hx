package dev;

using StringTools;

/** A single-quoted YAML string with its quotes; a quote inside it is written twice. */
@:re("'(?:[^']|'')*'") @:rawString abstract QueueSingleQuotedLit(String) from String to String {

	/** The string it spells. */
	public inline function decoded(): String {
		return this.substring(1, this.length - 1).replace("''", "'");
	}

}
