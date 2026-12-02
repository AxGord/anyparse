package unit.grammar.haxe;

import anyparse.grammar.haxe.AstPreds;
import anyparse.grammar.haxe.AstPredsS;
import anyparse.grammar.haxe.AstPredsT;
import anyparse.grammar.haxe.HaxeModuleParser;
import anyparse.grammar.haxe.HaxeModuleSpanParser;
import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.glue.HxComplexItems;
import anyparse.grammar.haxe.glue.HxLayoutWeight;
import sys.FileSystem;
import sys.io.File;
import unit.grammar.haxe.HxFormatterCorpusHelpers.HxTestCase;

using Lambda;
using StringTools;

/**
 * The differential census of the layout weight: the reflective `HxLayoutWeight` against the generated weight predicates
 * on every expression, metadata and declaration of a set of sources, parsed into the plain, trivia and spans families.
 * A difference is allowed only where the reflective call walk stops at its depth cap and the generated walk does not.
 */
final class HxLayoutWeightCensus {

	/** The AST families each source is parsed into: plain, trivia, spans. */
	private static inline final FAMILIES: Int = 3;

	/** Sources read. */
	public var files(default, null): Int = 0;

	/** Nodes weighed both ways. */
	public var nodes(default, null): Int = 0;

	/** Nodes whose only call sits below the reflective walk's depth cap. */
	public var beyondCap(default, null): Int = 0;

	/** One line per node the two weights disagree on. */
	public final diffs: Array<String> = [];

	public function new() {}

	/** Weighs every node of every source in `paths` both ways. */
	public function run(paths: Array<String>): Void {
		for (path in paths) {
			final source: Null<String> = sourceOf(path);
			if (source == null) continue;
			files++;
			for (family in 0...FAMILIES) {
				final module: Null<{}> = try parseIn(family, source) catch (exception: haxe.Exception) null;
				visit(module, family, path);
			}
		}
	}

	private function visit(v: Null<Any>, family: Int, path: String): Void { // noqa: avoid-any
		if (v == null) return;
		if (Reflect.isEnumValue(v)) {
			weigh(v, family, path);
			for (param in Type.enumParameters(v)) visit(param, family, path);
		} else if (Std.isOfType(v, Array)) {
			for (item in (cast v: Array<Any>)) visit(item, family, path); // noqa: avoid-any
		} else if (!Std.isOfType(v, String) && Reflect.isObject(v)) {
			weighTail(v, family, path);
			for (name in Reflect.fields(v)) visit(Reflect.field(v, name), family, path);
		}
	}

	/** An expression or a metadata: the reflective weight against the generated one. */
	private function weigh(v: EnumValue, family: Int, path: String): Void {
		final kind: String = kindOf(v);
		final pair: Null<Array<Int>> = switch kind {
			case 'HxExpr': [HxLayoutWeight.exprWeight(v), exprWeight(family, v)];
			case 'HxMetadata': [HxLayoutWeight.metaWeight(v), metadataWeight(family, v)];
			case _: null;
		};
		if (pair == null) return;
		nodes++;
		if (pair[0] == pair[1]) return;
		if (
			kind == 'HxExpr'
			&& pair[0] == HxLayoutWeight.EXPRESSION
			&& pair[1] == HxLayoutWeight.CALL
			&& !HxComplexItems.holdsCall(v)
			&& holdsCallAtAnyDepth(v)
		) {
			beyondCap++;
			return;
		}
		diffs.push('$path family $family ${Type.enumConstructor(v)}: ${pair[0]} -> ${pair[1]}');
	}

	/** A member or module-level declaration: the reflective tail against the generated one. */
	private function weighTail(v: {}, family: Int, path: String): Void {
		final member: Null<EnumValue> = Reflect.field(v, 'member');
		final decl: Null<EnumValue> = Reflect.field(v, 'decl');
		final pair: Null<Array<Int>> = if (member != null && Reflect.isEnumValue(member) && kindOf(member) == 'HxClassMember')
			[HxLayoutWeight.memberTailWeight(v), memberTail(family, v)]
		else if (decl != null && Reflect.isEnumValue(decl) && kindOf(decl) == 'HxDecl' && Reflect.hasField(v, 'modifiers'))
			[HxLayoutWeight.topLevelTailWeight(v), topLevelTail(family, v)]
		else
			null;
		if (pair == null) return;
		nodes++;
		if (pair[0] != pair[1]) diffs.push('$path family $family tail: ${pair[0]} -> ${pair[1]}');
	}

	/** Every `.hx` of this repository and the Pony tree, every `.hx` and `.hxtest` of the formatter fork. */
	public static function corpus(): Array<String> {
		final out: Array<String> = [];
		for (root in ['src', 'test', 'tools']) collect(root, out);
		final pony: Null<String> = Sys.getEnv('ANYPARSE_PONY');
		if (pony != null && pony != '' && FileSystem.isDirectory(pony)) collect(pony, out);
		final fork: Null<String> = HxFormatterCorpusHelpers.forkRoot();
		if (fork != null) collect(fork, out);
		return out;
	}

	private static function collect(dir: String, out: Array<String>): Void {
		if (!FileSystem.exists(dir)) return;
		final names: Array<String> = FileSystem.readDirectory(dir);
		for (name in names) {
			final path: String = '$dir/$name';
			if (FileSystem.isDirectory(path))
				collect(path, out);
			else if (name.endsWith('.hx') || name.endsWith('.hxtest'))
				out.push(path);
		}
	}

	/** A module's source, or a fork test's input section. */
	private static function sourceOf(path: String): Null<String> {
		if (!path.endsWith('.hxtest')) return File.getContent(path);
		final testCase: Null<HxTestCase> = HxFormatterCorpusHelpers.readHxTest(path);
		return testCase?.input;
	}

	private static function parseIn(family: Int, source: String): {} {
		return switch family {
			case 0: HaxeModuleParser.parse(source);
			case 1: HaxeModuleTriviaParser.parse(source);
			case _: HaxeModuleSpanParser.parse(source);
		};
	}

	/** The grammar enum a value belongs to, its family suffix (`HxExprT`, `HxExprS`) dropped. */
	private static function kindOf(v: EnumValue): String {
		final name: String = Type.getEnumName(Type.getEnum(v));
		final simple: String = name.substr(name.lastIndexOf('.') + 1);
		final suffix: String = simple.charAt(simple.length - 1);
		final paired: Bool = (name.indexOf('.trivia.') >= 0 && suffix == 'T') || (name.indexOf('.spans.') >= 0 && suffix == 'S');
		return paired ? simple.substr(0, simple.length - 1) : simple;
	}

	/** Whether a call or `new` stands anywhere below `v`, with no depth cap: what the reflective walk misses past its own. */
	private static function holdsCallAtAnyDepth(v: Null<Any>): Bool { // noqa: avoid-any
		if (v == null) return false;
		if (!Reflect.isEnumValue(v)) return Std.isOfType(v, Array)
			? (cast v: Array<Any>).exists(holdsCallAtAnyDepth) // noqa: avoid-any
			: !Std.isOfType(v, String)
				&& Reflect.isObject(v)
				&& Reflect.fields(v).exists(name -> holdsCallAtAnyDepth(Reflect.field(v, name)));
		final ctor: String = Type.enumConstructor(v);
		return ctor == 'Call' || ctor == 'NewExpr' || Type.enumParameters(v).exists(holdsCallAtAnyDepth);
	}

	private static function exprWeight(family: Int, v: EnumValue): Int {
		return switch family {
			case 0: AstPreds.exprLayoutWeight(cast v);
			case 1: AstPredsT.exprLayoutWeight(cast v);
			case _: AstPredsS.exprLayoutWeight(cast v);
		};
	}

	private static function metadataWeight(family: Int, v: EnumValue): Int {
		return switch family {
			case 0: AstPreds.metadataLayoutWeight(cast v);
			case 1: AstPredsT.metadataLayoutWeight(cast v);
			case _: AstPredsS.metadataLayoutWeight(cast v);
		};
	}

	private static function memberTail(family: Int, v: {}): Int {
		return switch family {
			case 0: AstPreds.memberTailLayoutWeight(cast v);
			case 1: AstPredsT.memberTailLayoutWeight(cast v);
			case _: AstPredsS.memberTailLayoutWeight(cast v);
		};
	}

	private static function topLevelTail(family: Int, v: {}): Int {
		return switch family {
			case 0: AstPreds.topLevelTailLayoutWeight(cast v);
			case 1: AstPredsT.topLevelTailLayoutWeight(cast v);
			case _: AstPredsS.topLevelTailLayoutWeight(cast v);
		};
	}

}
