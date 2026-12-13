package anyparse.grammar.shell;

import anyparse.runtime.ParseError;

using StringTools;
using Lambda;

/**
 * The source operands and complete execution actions bound by the find grammar.
 */
typedef ShellFindArguments = { final roots: Array<String>; final selectors: Array<String>; final commands: Array<Array<String>>; };

/**
 * An opaque argv word. Its delimiter lets the grammar consume an empty argument.
 */
@:re('[^\\x00]*\\x00') @:rawString abstract ArgWord(String) from String to String {}

/**
 * A global flag that can precede find's search roots.
 */
@:re('(?:-[HLP]|--|-O[0-9]+)\\x00') @:rawString abstract FindOption(String) from String to String {}

/**
 * A starting path before find's expression begins.
 */
@:re('(?!(?:-|[!()]\\x00))[^\\x00]+\\x00') @:rawString abstract FindRoot(String) from String to String {}

/**
 * A predicate that matches possible source file names or paths.
 */
@:re('-(?:i?(?:name|path|wholename|regex))\\x00') @:rawString abstract FindSelector(String) from String to String {}

/**
 * An execution action, including interactive forms whose commands stay outside automatic inspection.
 */
@:re('-(?:execdir|exec|okdir|ok)\\x00') @:rawString abstract FindActionName(String) from String to String {}

/**
 * The end of an execution action, expressed as a semicolon or a placeholder followed by plus.
 */
@:re('(?:;|\\{\\}\\x00\\+)\\x00') @:rawString abstract FindActionEnd(String) from String to String {}

/**
 * A word inside the action, where predicate spellings are command data.
 */
@:re('(?!(?:;|\\{\\}\\x00\\+)\\x00)[^\\x00]*\\x00') @:rawString abstract FindActionArg(String) from String to String {}

/**
 * A predicate or output action with an operand that supplies no source selector.
 */
@:re('-(?:amin|anewer|atime|cmin|cnewer|ctime|depth[+-]?[0-9]+|flags|fls|fprint0?|fstype|gid|group|ilname|inum|links|lname|'
	+ 'maxdepth|mindepth|mmin|mtime|newer[a-zA-Z]{0,2}|perm|printf|regextype|samefile|size|type|uid|used|user|xtype)\\x00')
@:rawString abstract FindValued(String) from String to String {}

/**
 * The formatted output action consumes a destination path and a format.
 */
@:re('-fprintf\\x00') @:rawString abstract FindTwoValues(String) from String to String {}

/**
 * The action's complete argument span. An unfinished action consumes its words without contributing a command.
 */
typedef FindAction = {

	final name: FindActionName;

	@:tryparse
	final command: Array<FindActionArg>;

	@:optional
	@:absentOnEof
	final end: Null<FindActionEnd>;

};

/**
 * The pattern owned by a source-selecting predicate.
 */
typedef FindSelection = { final name: FindSelector; final value: ArgWord; };

/**
 * A single non-selecting operand bound to its predicate or action.
 */
typedef FindValue = { final name: FindValued; final value: ArgWord; };

/**
 * A destination and format bound to the same output action.
 */
typedef FindValuePair = { final name: FindTwoValues; final first: ArgWord; final second: ArgWord; };

/**
 * The operand and action forms in find's expression after its roots.
 */
enum FindTerm {
	Action(action: FindAction);
	Selector(selection: FindSelection);
	TwoValues(pair: FindValuePair);
	Value(test: FindValue);
	Other(word: ArgWord);
}

/**
 * The grammar for find's global options, starting paths and expression in argv order.
 */
@:peg @:schema(anyparse.grammar.shell.ShellWordFormat) typedef FindArgList = {

	@:tryparse
	final options: Array<FindOption>;

	@:tryparse
	final roots: Array<FindRoot>;

	@:tryparse
	final terms: Array<FindTerm>;

};

/**
 * An xargs option that requires the following word as its value.
 */
@:re('(?:-[InPdLEsa]|--(?:max-args|max-procs|delimiter|max-lines|eof|max-chars|arg-file|process-slot-var))\\x00') @:rawString
abstract XargsValued(String) from String to String {}

/**
 * An xargs option occupying one word, including options with their values attached.
 */
@:re('-(?!--?\\x00)[^\\x00]*\\x00') @:rawString abstract XargsFlag(String) from String to String {}

/**
 * The optional separator before the xargs command.
 */
@:re('(?:--\\x00)?') @:rawString abstract XargsStop(String) from String to String {}

/**
 * The following word belongs to the option even if it looks like a command or another flag.
 */
typedef XargsValue = { final name: XargsValued; final value: ArgWord; };

/**
 * A whole xargs option, including a separate value where the option takes one.
 */
enum XargsOption {
	Valued(option: XargsValue);
	Flag(option: XargsFlag);
}

/**
 * The grammar for binding the command words after the xargs options.
 */
@:peg @:schema(anyparse.grammar.shell.ShellWordFormat) typedef XargsArgList = {

	@:tryparse
	final options: Array<XargsOption>;

	final stop: XargsStop;

	@:tryparse
	final command: Array<ArgWord>;

};

@:build(anyparse.macro.Build.buildParser(anyparse.grammar.shell.ShellUtilityArguments.FindArgList))
@:nullSafety(Strict) private class FindArgParser {}

@:build(anyparse.macro.Build.buildParser(anyparse.grammar.shell.ShellUtilityArguments.XargsArgList))
@:nullSafety(Strict) private class XargsArgParser {}

/**
 * The one answer to "which find arguments select files or name an action, and where does an xargs command start?"
 * The generated readers consume framed argv words already projected by the shell grammar. Framing preserves empty
 * arguments and whitespace inside a word, and shell argv cannot contain the delimiter.
 */
@:nullSafety(Strict) final class ShellUtilityArguments {

	private static inline final BOUNDARY: String = '\x00';

	/** Bind the roots, source selectors and complete exec action commands of a find invocation. */
	public static function find(args: Array<String>): Null<ShellFindArguments> {
		final source: Null<String> = frame(args);
		if (source == null) return null;
		final parsed: FindArgList = try FindArgParser.parse(source) catch (_: ParseError) return null;
		final selectors: Array<String> = [];
		final commands: Array<Array<String>> = [];
		for (term in parsed.terms) switch term {
			case Selector(selection):
				selectors.push(unframe(selection.value));
			case Action(action) if (action.end != null && (action.name == '-exec\x00' || action.name == '-execdir\x00')):
				commands.push(action.command.map(unframe));
			case _:
		}
		return { roots: parsed.roots.map(unframe), selectors: selectors, commands: commands };
	}

	/** Bind the command following xargs' options and their operands. */
	public static function xargs(args: Array<String>): Array<String> {
		final source: Null<String> = frame(args);
		if (source == null) return [];
		final parsed: XargsArgList = try XargsArgParser.parse(source) catch (_: ParseError) return [];
		return parsed.command.map(unframe);
	}

	private static function frame(args: Array<String>): Null<String>
		return args.exists(word -> word.contains(BOUNDARY)) ? null : args.map(word -> word + BOUNDARY).join('');

	private static function unframe(word: String): String return word.substr(0, word.length - BOUNDARY.length);

}
