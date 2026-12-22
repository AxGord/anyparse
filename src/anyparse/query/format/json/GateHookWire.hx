package anyparse.query.format.json;

import anyparse.grammar.json.JEntry;
import anyparse.grammar.json.JsonFormat;
import anyparse.grammar.json.JsonNative;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueTools;
import anyparse.grammar.json.JValueWriter;

/** The hook fields the read gate uses. Missing and non-string fields have empty values. */
typedef GateHookPayload = {
	final cwd: String;
	final event: String;
	final tool: String;
	final command: String;
	final pattern: String;
	final path: String;
	final glob: String;
	final type: String;
};

/** The hook responses that carry output back to Claude. */
enum GateHookDecision {
	Deny(reason: String);
	Warn(reason: String);
	Context;
}

/** JSON wire format of the Claude hook events accepted by `gate-hook`. */
@:nullSafety(Strict) final class GateHookWire {

	/**
	 * The wire uses strict JSON syntax. The document parser also accepts trailing separators for edits.
	 * Keep the native values at this boundary, where each field defaults to an empty string unless it is a string.
	 */
	public static function read(input: String): GateHookPayload {
		final payload: Any = JsonNative.parse(input); // noqa: avoid-any
		if (payload == null) throw new haxe.Exception('expected a hook payload object');
		final toolInput: Null<Any> = JsonNative.isObject(payload) ? JsonNative.field(payload, 'tool_input') : null; // noqa: avoid-any
		return {
			cwd: text(payload, 'cwd'),
			event: text(payload, 'hook_event_name'),
			tool: text(payload, 'tool_name'),
			command: text(toolInput, 'command'),
			pattern: text(toolInput, 'pattern'),
			path: text(toolInput, 'path'),
			glob: text(toolInput, 'glob'),
			type: text(toolInput, 'type')
		};
	}

	public static function write(decision: GateHookDecision, context: String): String {
		final event: String = decision.match(Context) ? 'SubagentStart' : 'PreToolUse';
		final fields: Array<JEntry> = switch decision {
			case Deny(reason): [
				JValueTools.entry('permissionDecision', JString('deny')),
				JValueTools.entry('permissionDecisionReason', JString(reason))
			];
			case Warn(reason): [
				JValueTools.entry('additionalContext', JString('apq gate WARNING (allowed): $reason'))
			];
			case Context: [JValueTools.entry('additionalContext', JString(context))];
		};
		fields.unshift(JValueTools.entry('hookEventName', JString(event)));
		final output: JValue = JObject([JValueTools.entry('hookSpecificOutput', JObject(fields))]);
		return '${JValueWriter.write(output, JsonFormat.instance.compactWriteOptions)}\n';
	}

	private static function text(value: Null<Any>, key: String): String { // noqa: avoid-any
		if (value == null || !JsonNative.isObject(value)) return '';
		final held: Null<Any> = JsonNative.field(value, key); // noqa: avoid-any
		return held != null && JsonNative.isString(held) ? (held: String) : '';
	}

}
