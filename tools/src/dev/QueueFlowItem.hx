package dev;

import anyparse.grammar.json.JStringLit;

/** One item of a `QueueFlowList`. A double-quoted one has the escapes of a JSON string, the only ones the queue tools write. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws enum QueueFlowItem {
	Quoted(text: JStringLit);
	SingleQuoted(text: QueueSingleQuotedLit);
	Plain(text: QueuePlainLit);
}
