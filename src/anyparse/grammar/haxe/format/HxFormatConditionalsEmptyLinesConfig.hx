package anyparse.grammar.haxe.format;

/**
 * Nested `emptyLines.conditionalsEmptyLines` section of a haxe-formatter `hxformat.json` config, the fork's
 * `ConditionalEmptyLinesConfig`: exact blank-line counts between a conditional-compilation marker and the branch body
 * beside it, all defaulting to `0` (the marker tight). `afterIf` also follows `#elseif <cond>` and `beforeElse` also
 * precedes `#elseif`, as the fork reads them. The fork's `beforeError` / `afterError` are not modelled.
 *
 * `multilineOnly` is an anyparse extension with no fork counterpart: when `true`, the counts apply only to a region one of
 * whose branches spans several lines (several members, or one written over several lines); a region whose branches are
 * each one line stays tight.
 *
 * `membersOnly` is one too: when `true`, the counts apply only to a region of type members, and every marker of a region
 * of statements stays tight.
 */
@:peg typedef HxFormatConditionalsEmptyLinesConfig = {

	@:optional
	var afterIf: Int;

	@:optional
	var beforeElse: Int;

	@:optional
	var afterElse: Int;

	@:optional
	var beforeEnd: Int;

	@:optional
	var multilineOnly: Bool;

	@:optional
	var membersOnly: Bool;

};
