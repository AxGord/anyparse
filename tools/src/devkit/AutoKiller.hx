package devkit;

using StringTools;

import anyparse.query.ArmTypePath;
import anyparse.query.SourceText;

@:re('(?:[a-z_][A-Za-z0-9_]*\\.)*[A-Z][A-Za-z0-9_]*(?:\\.[A-Z][A-Za-z0-9_]*(?=\\.))?') @:rawString
private abstract AutoKillerType(String) from String to String {}

@:re('[A-Za-z_][A-Za-z0-9_]*') @:rawString private abstract AutoKillerMember(String) from String to String {}

#if !macro
@:build(anyparse.macro.Build.buildParser(devkit.AutoKiller)) private class AutoKillerParser {}
#end
/** Reads automatic killer declarations in the tool and during fixture discovery. */

@:nullSafety(Strict) class AutoKillerReader {

	private static final PREFIX: String = 'auto:';

	/** Whether a killer name is reserved for generated mutants. */
	public static function isAuto(name: String): Bool {
		return name.startsWith(PREFIX);
	}

	/** Address the declaring class even when another class in its module has a same-named method. */
	public static function selectorOf(type: String, member: String): String {
		return '${ArmTypePath.SUB_KIND}:${SourceText.lastSegment(type)} >> FnMember:$member';
	}

	#if macro
	/** The compiler provides the member expression when discovery is itself running as a macro. */
	public static function parse(name: String): Null<AutoKiller> {
		if (!isAuto(name)) return null;
		final text: String = name.substr(PREFIX.length);
		final position: haxe.macro.Expr.Position = haxe.macro.Context.currentPos();
		final expression: haxe.macro.Expr = try haxe.macro.Context.parse(text, position) catch (exception: haxe.Exception) return null;
		return switch expression.expr {
			case EField(owner, member):
				final type: String = haxe.macro.ExprTools.toString(owner);
				text == '$type.$member' ? { type: type, member: member } : null;
			case _: null;
		};
	}
	#else
	/** Read a target using the automatic killer grammar. */
	public static inline function parse(name: String): Null<AutoKiller> {
		return AutoKillerParser.parse(name);
	}
	#end

}

/** The one answer to "what member does an automatic control killer name". */
@:peg @:schema(anyparse.grammar.haxe.HaxeFormat) typedef AutoKiller = {

	@:lead('auto:')
	var type: AutoKillerType;

	@:lead('.')
	var member: AutoKillerMember;

};
