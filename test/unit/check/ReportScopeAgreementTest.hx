package unit.check;

import anyparse.check.Check;
import anyparse.check.LintConfig;
import anyparse.check.Linter;
import anyparse.check.SourceEntry;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.FileIdentity;
import anyparse.query.SymbolIndex;

using StringTools;
using anyparse.util.Groups;
using Lambda;

/** A project of a few files, and the rule its whole lint must report in. */
private typedef Project = {

	final rule: String;
	final files: Array<SourceEntry>;

	/** The file the rule's fix writes besides the finding's own: a run without it reports and does not fix. */
	@:optional
	final needs: String;

};

/**
 * A finding on a file is the same whichever other files the run reports over: for each builtin rule and each small project,
 * the lint of every part of the project answers for a file of that part what the lint of the whole project answers for it, the
 * message included. A rule that truly reports by scope says so with `ScopeDependent` and is left out.
 *
 * The other files of the project are always its declared `resolutionRoots`, as they are for a person linting one file, so a rule
 * that reads its evidence from there agrees by construction and one that reads it from the run's files does not.
 */
@:nullSafety(Strict) @:access(unit.check.CrossScopeSoundnessTest) class ReportScopeAgreementTest extends Test {

	/** One parameter more than `max-parameters` allows by default. */
	private static inline final EIGHT: String = 'a:Int, b:Int, c:Int, d:Int, e:Int, f:Int, g:Int, h:Int';

	/** The options a rule needs to judge a public declaration at all. */
	private static final CONFIG: String = '{"rules": {"prefer-read-only-array": {"closedWorld": true}, "helper-copy": {'
		+ '"homes": ["pkg/Home"]}, "map-as-set": {"bits": "pkg.Bits"}}}';

	/** A type of the project named as a pure std one, whose method runs code. */
	private static final OWN_MATH: SourceEntry = at(
		'Math',
		'class Math {\n\tpublic static var calls:Int = 0;\n\n\tpublic static function abs(v:Int):Int {\n\t\treturn calls += v;\n\t}\n}'
	);

	/** The rules whose fix finds its sites again, and finds more of them in a part than in the whole project. */
	private static final REJUDGED: Array<String> = ['unnecessary-switch', 'join-override-chain'];

	private static final PROJECTS: Array<Project> = [
		{
			rule: 'duplicate-comparator',
			needs: 'pkg/B.hx',
			files: [
				at(
					'A',
					'class A {\n\tpublic static function f(xs:Array<String>):Void {\n\t\txs.sort((a, b) -> b.length - a.length);\n\t}\n}'
				),
				at(
					'B',
					'class B {\n\tpublic static function g(ys:Array<String>):Void {\n\t\tys.sort((x, y) -> y.length - x.length);\n\t}\n}'
				)
			]
		},
		{
			rule: 'callback-out-param',
			needs: 'pkg/Lib.hx',
			files: [
				at(
					'Lib',
					'typedef Job = {\n\tfinal id:Int;\n\t@:optional\n\tfinal counted:Null<Int->Void>;\n}\n\nclass Lib {\n\tpublic static '
					+ 'function run(job:Job):Int {\n\t\tif (job.counted != null) job.counted(job.id * 2);\n\t\treturn job.id;\n\t}\n}'
				),
				at(
					'User',
					'class User {\n\tpublic static function main():Void {\n\t\tvar total:Null<Int> = null;\n'
					+ '\t\tfinal status:Int = Lib.run({id: 1, counted: sum -> total = sum});\n\t\ttrace(status, total);\n\t}\n}'
				),
				at('Other', 'class Other {\n\tpublic static function go():Int {\n\t\treturn Lib.run({id: 2});\n\t}\n}')
			]
		},
		{
			// two callers each refuse the fold: the finding names one of them, the same one from every part
			rule: 'callback-out-param',
			files: [
				at(
					'Lib',
					'typedef Job = {\n\tfinal id:Int;\n\t@:optional\n\tfinal counted:Null<Int->Void>;\n}\n\nclass Lib {\n\tpublic static '
					+ 'function run(job:Job):Int {\n\t\tif (job.counted != null) job.counted(job.id * 2);\n\t\treturn job.id;\n\t}\n}'
				),
				at(
					'One',
					'class One {\n\tpublic static function first():Void {\n\t\tvar total:Null<Int> = null;\n'
					+ '\t\ttrace(1 + Lib.run({id: 1, counted: sum -> total = sum}));\n\t\ttrace(total);\n\t}\n}'
				),
				at(
					'Two',
					'class Two {\n\tpublic static function second():Void {\n\t\tvar total:Null<Int> = null;\n'
					+ '\t\ttrace(2 + Lib.run({id: 2, counted: sum -> total = sum}));\n\t\ttrace(total);\n\t}\n}'
				)
			]
		},
		{
			rule: 'avoid-reflection',
			files: [
				at('H', 'class H {\n\tpublic static function get(o:Dynamic):Dynamic {\n\t\treturn Reflect.field(o, "x");\n\t}\n}'),
				at(
					'M',
					'import haxe.macro.Expr;\n\nclass M {\n\tpublic static macro function build():Expr {\n\t\tH.get(null);\n'
					+ '\t\treturn macro null;\n\t}\n}'
				),
				at('R', 'class R {\n\tpublic static function run(o:Dynamic):Dynamic {\n\t\treturn H.get(o);\n\t}\n}')
			]
		},
		{
			rule: 'prefer-inline',
			files: [
				at(
					'A',
					'class A {\n\tpublic function new() {}\n\n\tpublic function next(i:Int):Int {\n\t\treturn i + 1;\n\t}\n\n'
					+ '\tpublic function prior(i:Int):Int {\n\t\treturn i - 1;\n\t}\n}'
				),
				at(
					'B',
					'class B {\n\tpublic static function f(a:A):Int {\n\t\tfinal step:Int->Int = a.next;\n\t\treturn step(a.prior(2));\n'
					+ '\t}\n}'
				)
			]
		},
		{
			rule: 'default-repeated-argument',
			needs: 'pkg/U.hx',
			files: [
				at('K', 'class K {\n\tpublic static inline final T:Int = 3000;\n}'),
				at('S', 'class S {\n\tpublic static function wait(ms:Int):Bool {\n\t\treturn ms > 0;\n\t}\n}'),
				at('U', 'class U {\n\tpublic static function f():Void {\n\t\tS.wait(K.T);\n\t\tS.wait(K.T);\n\t}\n}')
			]
		},
		{
			rule: 'prefer-read-only-array',
			files: [
				at(
					'A',
					'final class A {\n\tpublic var reached:Array<Int> = [];\n\tpublic var lonely:Array<Int> = [];\n\n'
					+ '\tpublic function new() {}\n\n\tpublic function size():Int {\n\t\treturn reached.length + lonely.length;\n\t}\n}'
				),
				at('B', 'class B {\n\tpublic static function f(a:A):Void {\n\t\ta.reached.push(1);\n\t}\n}')
			]
		},
		{
			rule: 'prefer-read-only-array',
			needs: 'pkg/B.hx',
			files: [
				at('A', 'final class A {\n\tpublic static function hand(list:Array<Int>):Int {\n\t\treturn B.take(list);\n\t}\n}'),
				at('B', 'final class B {\n\tpublic static function take(taken:Array<Int>):Int {\n\t\treturn taken.length;\n\t}\n}')
			]
		},
		{
			rule: 'unused-return-value',
			files: [
				at('A', 'class A {\n\tpublic static function f():Void {\n\t\tB.make();\n\t\ttrace(1);\n\t}\n}'),
				at('B', 'class B {\n\tpublic static function make():Int {\n\t\treturn 1;\n\t}\n}')
			]
		},
		{
			rule: 'prefer-existing-typedef',
			files: [
				at('A', 'typedef A = { left:Int, right:Int }'),
				at('B', 'class B {\n\tpublic static function f(p:{ left:Int, right:Int }):Int {\n\t\treturn p.left + p.right;\n\t}\n}')
			]
		},
		{
			rule: 'unused-import',
			files: [
				at('A', 'class A {\n\tpublic static inline final LIMIT:Int = 1;\n}'),
				at('B', 'import pkg.A.*;\n\nclass B {\n\tpublic static function f():Int {\n\t\treturn 2;\n\t}\n}')
			]
		},
		{
			rule: 'prefer-final-typedef-fields',
			files: [
				at('A', 'typedef A = {\n\tvar reached:Int;\n}\n\ntypedef Lonely = {\n\tvar lonely:Int;\n}'),
				at('B', 'class B {\n\tpublic static function f(a:A):Void {\n\t\ta.reached = 5;\n\t}\n}')
			]
		},
		{
			rule: 'trivial-getter',
			files: [
				at(
					'A',
					'class A implements Named {\n\tpublic var reached(get, never):Int;\n\tpublic var lonely(get, never):Int;\n\n'
					+ '\tvar _reached:Int = 0;\n\tvar _lonely:Int = 0;\n\n\tpublic function new() {}\n\n\tfunction get_reached():Int {\n'
					+ '\t\treturn _reached;\n\t}\n\n\tfunction get_lonely():Int {\n\t\treturn _lonely;\n\t}\n}'
				),
				at('Named', 'interface Named {\n\tpublic var reached(get, never):Int;\n}')
			]
		},
		{
			rule: 'trivial-getter',
			needs: 'pkg/B.hx',
			files: [
				at(
					'A',
					'class A {\n\tpublic var reached(get, never):Int;\n\n\tvar _reached:Int = 0;\n\n\tpublic function new() {}\n\n'
					+ '\tfunction get_reached():Int {\n\t\treturn _reached;\n\t}\n}'
				),
				at('B', 'class B extends A {\n\tpublic function twice():Int {\n\t\treturn _reached * 2;\n\t}\n}')
			]
		},
		{
			rule: 'overridden-inline',
			files: [
				at('A', 'class A {\n\tpublic function new() {}\n\n\tpublic inline function reached():Int {\n\t\treturn 1;\n\t}\n}'),
				at('B', 'class B extends A {\n\toverride public function reached():Int {\n\t\treturn 2;\n\t}\n}')
			]
		},
		{
			rule: 'impossible-cast',
			files: [
				at('A', 'class A {\n\tpublic function new() {}\n}\n\nclass Apart {\n\tpublic function new() {}\n}'),
				at('B', 'import pkg.A.Apart;\n\nclass B {\n\tpublic static function f(a:A):Apart {\n\t\treturn cast(a, Apart);\n\t}\n}')
			]
		},
		{
			rule: 'impossible-is-check',
			files: [
				at('A', 'class A {\n\tpublic function new() {}\n}\n\nclass Apart {\n\tpublic function new() {}\n}'),
				at('B', 'import pkg.A.Apart;\n\nclass B {\n\tpublic static function f(a:A):Bool {\n\t\treturn a is Apart;\n\t}\n}')
			]
		},
		{
			rule: 'redundant-upcast',
			files: [
				at('Base', 'class Base {}'),
				at('Sub', 'class Sub extends Base {}'),
				at(
					'User',
					'class User {\n\tpublic static function f(s:Sub):Base {\n\t\tfinal b:Base = cast(s, Base);\n\t\treturn b;\n\t}\n}'
				)
			]
		},
		{
			rule: 'unreachable-catch',
			files: [
				at('Base', 'class Base {}'),
				at('Sub', 'class Sub extends Base {}'),
				at(
					'User',
					'class User {\n\tpublic static function f():Void {\n\t\ttry {\n\t\t\tg();\n\t\t} catch (e:Base) {\n\t\t\tone();\n'
					+ '\t\t} catch (e:Sub) {\n\t\t\ttwo();\n\t\t}\n\t}\n}'
				)
			]
		},
		{
			rule: 'unused-case-binder',
			files: [
				at('Codes', 'enum abstract Codes(Int) {\n\tfinal reached = 1;\n}'),
				at(
					'User',
					'class User {\n\tpublic static function f(pair:Pair):Int {\n\t\tswitch pair {\n\t\t\tcase Both(other, reached): '
					+ 'return other;\n\t\t}\n\t}\n\n\tpublic static function g(pair:Pair):Int {\n\t\tswitch pair {\n'
					+ '\t\t\tcase Both(other, lonely): return other;\n\t\t}\n\t}\n}\n\nenum Pair {\n\tBoth(x:Int, y:Int);\n}'
				)
			]
		},
		{
			rule: 'empty-case-arm',
			files: [
				at('D', 'class D {\n\tpublic var code:Int;\n}'),
				at(
					'User',
					'class User {\n\tpublic static function f(d:D):Void {\n\t\tswitch d.code {\n\t\t\tcase 1: trace(1);\n'
					+ '\t\t\tcase 2:\n\t\t}\n\t}\n}'
				)
			]
		},
		{
			rule: 'extract-repeated-expression',
			files: [
				at('D', 'class D {\n\tpublic final inner:Inner;\n}\n\nclass Inner {\n\tpublic final code:Int;\n}'),
				OWN_MATH,
				at(
					'User',
					'class User {\n\tpublic static function f(d:D):Void {\n\t\ttrace(d.inner.code);\n\t\ttrace(d.inner.code);\n'
					+ '\t\ttrace(d.inner.code);\n\t}\n\n\tpublic static function g(v:Int):Void {\n\t\ttrace(Math.abs(v));\n'
					+ '\t\ttrace(Math.abs(v));\n\t\ttrace(Math.abs(v));\n\t}\n}'
				)
			]
		},
		{
			rule: 'redundant-tostring',
			files: [
				at('K', 'class K {\n\tpublic function new() {}\n\n\tpublic function toString():String {\n\t\treturn \'k\';\n\t}\n}'),
				at('Src', 'class Src {\n\tpublic function make():K {\n\t\treturn new K();\n\t}\n}'),
				at(
					'User',
					'@:nullSafety(Strict) class User {\n\tpublic static function f(o:Src):String {\n'
					+ '\t\treturn \'$${o.make().toString()}\';\n\t}\n}'
				)
			]
		},
		{
			rule: 'helper-copy',
			files: [
				at(
					'Copy',
					'class Copy {\n\tpublic static function padded(s:String, width:Int):String {\n\t\tvar out:String = s;\n'
					+ '\t\twhile (out.length < width) out = \' \' + out;\n\t\treturn out;\n\t}\n}'
				),
				at(
					'Home',
					'class Home {\n\tpublic static function lpad(text:String, size:Int):String {\n\t\tvar grown:String = text;\n'
					+ '\t\twhile (grown.length < size) grown = \' \' + grown;\n\t\treturn grown;\n\t}\n}'
				)
			]
		},
		{
			// two constants agree as often: which one is named is no matter of the order the run read the files in
			rule: 'default-repeated-argument',
			files: [
				at('K', 'class K {\n\tpublic static inline final T:Int = 3000;\n\tpublic static inline final P:Int = 50;\n}'),
				at('S', 'class S {\n\tpublic static function wait(ms:Int):Bool {\n\t\treturn ms > 0;\n\t}\n}'),
				at('U', 'class U {\n\tpublic static function f():Void {\n\t\tS.wait(K.T);\n\t\tS.wait(K.T);\n\t}\n}'),
				at('V', 'class V {\n\tpublic static function f():Void {\n\t\tS.wait(K.P);\n\t\tS.wait(K.P);\n\t}\n}')
			]
		},
		{
			// two typedefs spell the structure: the message names them in one order
			rule: 'prefer-existing-typedef',
			files: [
				at('A', 'typedef A = { left:Int, right:Int }'),
				at('B', 'typedef B = { left:Int, right:Int }'),
				at('C', 'class C {\n\tpublic static function f(p:{ left:Int, right:Int }):Int {\n\t\treturn p.left + p.right;\n\t}\n}')
			]
		},
		{
			// the caller only hands its own callback on: each caller of that caller must be rewritten with it
			rule: 'callback-out-param',
			needs: 'pkg/Other.hx',
			files: [
				at(
					'Lib',
					'typedef Job = {\n\tfinal id:Int;\n\t@:optional\n\tfinal counted:Null<Int->Void>;\n}\n\nclass Lib {\n\tpublic static '
					+ 'function run(job:Job):Int {\n\t\tif (job.counted != null) job.counted(job.id * 2);\n\t\treturn job.id;\n\t}\n\n'
					+ '\tpublic static function relay(?counted:Int->Void):Int {\n\t\treturn run({id: 3, counted: counted});\n\t}\n}'
				),
				at(
					'User',
					'class User {\n\tpublic static function main():Void {\n\t\tvar total:Null<Int> = null;\n'
					+ '\t\tfinal status:Int = Lib.relay(sum -> total = sum);\n\t\ttrace(status, total);\n\t}\n}'
				),
				at('Other', 'class Other {\n\tpublic static function go():Int {\n\t\treturn Lib.relay();\n\t}\n}')
			]
		},
		{
			// the options are built by a function of another file, which loses the callback's parameter with the fold
			rule: 'callback-out-param',
			needs: 'pkg/Made.hx',
			files: [
				at(
					'Lib',
					'typedef Job = {\n\tfinal id:Int;\n\t@:optional\n\tfinal counted:Null<Int->Void>;\n}\n\nclass Lib {\n\tpublic static '
					+ 'function run(job:Job):Int {\n\t\tif (job.counted != null) job.counted(job.id * 2);\n\t\treturn job.id;\n\t}\n}'
				),
				at(
					'Made',
					'import pkg.Lib.Job;\n\nclass Made {\n\tpublic static function make(id:Int, whole:Int->Void):Job {\n'
					+ '\t\treturn {id: id, counted: whole};\n\t}\n}'
				),
				at(
					'User',
					'class User {\n\tpublic static function main():Void {\n\t\tvar total:Null<Int> = null;\n'
					+ '\t\tfinal status:Int = Lib.run(Made.make(3, sum -> total = sum));\n\t\ttrace(status, total);\n\t}\n}'
				)
			]
		},
		{
			// a callback's parameter is retyped in the interface and in every implementation, or nowhere
			rule: 'prefer-read-only-array',
			needs: 'pkg/B.hx',
			files: [
				at('A', 'interface A {\n\tfunction each(visit:(items:Array<Int>)->Void):Void;\n}'),
				at(
					'B',
					'final class B implements A {\n\tpublic function new() {}\n\n'
					+ '\tpublic function each(visit:(items:Array<Int>)->Void):Void {\n\t\tvisit([1]);\n\t}\n}'
				)
			]
		},
		{
			// the typedef no other module may name: the message says so in the same words wherever its file is spelled from
			rule: 'prefer-existing-typedef',
			files: [
				at(
					'A',
					'private typedef Pair = { left:Int, right:Int }\n\nclass A {\n\tpublic static function f(p:Pair):Int {\n'
					+ '\t\treturn p.left;\n\t}\n}'
				),
				at('B', 'class B {\n\tpublic static function f(p:{ left:Int, right:Int }):Int {\n\t\treturn p.left + p.right;\n\t}\n}')
			]
		},
		{
			rule: 'unnecessary-switch',
			files: [
				OWN_MATH,
				at(
					'User',
					'class User {\n\tpublic static function f(v:Int):Void {\n\t\tswitch Math.abs(v) {\n\t\t\tcase _: trace(1);\n\t\t}\n'
					+ '\t}\n\n\tpublic static function g(v:Int):Void {\n\t\tswitch v {\n\t\t\tcase _: trace(1);\n\t\t}\n\t}\n}'
				)
			]
		},
		{
			rule: 'join-override-chain',
			files: [
				OWN_MATH,
				at(
					'User',
					'class User {\n\tpublic static function f(v:Int):Int {\n\t\tvar out:Int = 1;\n\t\tswitch Math.abs(v) {\n\t\t\tcase '
					+ '1: out = 2;\n\t\t\tcase _:\n\t\t}\n\t\tswitch v {\n\t\t\tcase 3: out = 3;\n\t\t\tcase _:\n\t\t}\n\t\treturn out;\n'
					+ '\t}\n\n\tpublic static function g(v:Int):Int {\n\t\tvar out:Int = 1;\n\t\tswitch v {\n\t\t\tcase 1: out = 2;\n'
					+ '\t\t\tcase _:\n\t\t}\n\t\tswitch v {\n\t\t\tcase 3: out = 3;\n\t\t\tcase _:\n\t\t}\n\t\treturn out;\n\t}\n}'
				)
			]
		},
		{
			rule: 'static-constant',
			files: [
				at('Built', '@:autoBuild(pkg.Mac.build()) interface Built {}'),
				at(
					'User',
					'class User implements Built {\n\tprivate final reached:Int = 5;\n\n\tpublic function new() {}\n\n'
					+ '\tpublic function get():Int {\n\t\treturn reached;\n\t}\n}\n\nclass Apart {\n\tprivate final lonely:Int = 5;\n\n'
					+ '\tpublic function new() {}\n\n\tpublic function get():Int {\n\t\treturn lonely;\n\t}\n}'
				)
			]
		},
		{
			rule: 'map-as-set',
			files: [
				at('Bits', 'abstract Bits<T>(Int) {\n\tpublic inline function new() {\n\t\tthis = 0;\n\t}\n}'),
				at('Flag', 'enum abstract Flag(Int) {\n\tfinal A = 1;\n\tfinal B = 2;\n}'),
				at(
					'User',
					'class User {\n\tpublic static function f(xs:Array<Flag>):Int {\n\t\tvar seen:Map<Flag, Bool> = [];\n\t\tvar n:Int = '
					+ '0;\n\t\tfor (x in xs) {\n\t\t\tif (seen.exists(x)) n++;\n\t\t\tseen[x] = true;\n\t\t}\n\t\treturn n;\n\t}\n}'
				)
			]
		},
		{
			rule: 'join-array-pushes',
			files: [
				at(
					'A',
					'class A {\n\tpublic var reached:Array<Int> = [];\n\n\tpublic function new() {\n\t\treached.push(1);\n\t}\n\n'
					+ '\tpublic function size():Int {\n\t\treturn reached.length;\n\t}\n}\n\nclass Apart {\n'
					+ '\tpublic var lonely:Array<Int> = [];\n\n\tpublic function new() {\n\t\tlonely.push(1);\n\t}\n\n'
					+ '\tpublic function size():Int {\n\t\treturn lonely.length;\n\t}\n}'
				),
				at('B', 'class B {\n\tpublic static function f(a:A):Void {\n\t\ta.reached = [];\n\t}\n}')
			]
		},
		{
			// a file that does not parse may store a null in the map it names
			rule: 'redundant-map-exists',
			files: [
				at(
					'A',
					'class A {\n\tprivate final reached:Map<String, Int> = [];\n\tprivate final lonely:Map<String, Int> = [];\n\n'
					+ '\tpublic function new() {\n\t\treached[\'a\'] = 1;\n\t\tlonely[\'a\'] = 1;\n\t}\n\n'
					+ '\tpublic function f(k:String):Int {\n\t\treturn reached.exists(k) ? reached[k] : 0;\n\t}\n\n'
					+ '\tpublic function g(k:String):Int {\n\t\treturn lonely.exists(k) ? lonely[k] : 0;\n\t}\n}'
				),
				at('B', 'class B { reached reached (')
			]
		},
		{
			rule: 'field-init-at-declaration',
			files: [
				at(
					'A',
					'class A {\n\tpublic var reached:Int;\n\tpublic var lonely:Int;\n\n\tpublic function new() {\n\t\ttrace(1);\n'
					+ '\t\treached = 3;\n\t\tlonely = 3;\n\t}\n}'
				),
				at('B', 'class B {\n\tpublic static function f(a:A):Void {\n\t\ta.reached = 9;\n\t}\n}')
			]
		},
		{
			// a constructor written bare names its enum nowhere
			rule: 'prefer-private-secondary-type',
			files: [
				at(
					'A',
					'class A {\n\tpublic static function f(k:Reached):Int {\n\t\treturn k == null ? 0 : 1;\n\t}\n\n'
					+ '\tpublic static function g(k:Lonely):Int {\n\t\treturn k == null ? 0 : 1;\n\t}\n}\n\n'
					+ 'enum Reached {\n\tAlpha;\n\tBeta;\n}\n\nenum Lonely {\n\tGamma;\n\tDelta;\n}'
				),
				at('B', 'import pkg.A;\n\nclass B {\n\tpublic static function f():Int {\n\t\treturn A.f(Alpha);\n\t}\n}')
			]
		},

		{
			rule: 'shadowing-case-binder',
			files: [
				at('Codes', 'enum abstract Codes(Int) {\n\tfinal reached = 1;\n}'),
				at(
					'User',
					'class User {\n\tvar reached:String = \'r\';\n\tvar lonely:String = \'l\';\n\n\tpublic function f(v:String):Void {\n'
					+ '\t\tswitch v {\n\t\t\tcase reached: trace(1);\n\t\t}\n\t}\n\n\tpublic function g(v:String):Void {\n'
					+ '\t\tswitch v {\n\t\t\tcase lonely: trace(1);\n\t\t}\n\t}\n}'
				)
			]
		},
		{
			// an interface the run does not hold still tells its method from the class's own
			rule: 'max-parameters',
			files: [
				at('Wide', 'interface Wide {\n\tfunction f($EIGHT):Void;\n}'),
				at('Impl', 'class Impl implements Wide {\n\tpublic function f($EIGHT):Void {}\n\n\tpublic function own($EIGHT):Void {}\n}')
			]
		}
	];

	/** The rules no project here fires. A rule that reads other files than the one it reports on does not belong here. */
	private static final UNREACHED: Array<String> = [
		'always-null-comparison',
		'assignment-in-condition',
		'asymmetric-branch-braces',
		'avoid-any',
		'avoid-haxe-json',
		'c-precedence-trap',
		'case-pattern-separator',
		'catch-dynamic',
		'collapse-nested-switch',
		'collapsible-else-if',
		'collapsible-if',
		'comment-width',
		'comparison-to-boolean',
		'complexity',
		'cond-assign-merge',
		'cond-region-merge',
		'constant-condition',
		'dead-binder-counter-loop',
		'dead-code',
		'dead-null-coalescing',
		'dead-null-guard',
		'dead-safe-nav',
		'dead-store',
		'doc-comment-continuation',
		'doc-length',
		'doc-measurement-claim',
		'double-negation',
		'duplicate-case',
		'duplicate-import',
		'duplicate-ternary-branches',
		'empty-ambient-source',
		'empty-block',
		'empty-comment',
		'empty-doc-tag',
		'empty-statement',
		'english-comments',
		'explicit-local-type',
		'explicit-type',

		'field-init-in-constructor',
		'fix-text-syntax',
		'fragmented-doc-comment',
		'group-safe-nav',
		'guard-continue',
		'guard-pin-arm-reach',
		'guard-return',
		'hand-rolled-flag-set',
		'hand-source-scanner',
		'hoist-branch-string-affix',
		'hoist-common-branch-head',
		'hoist-common-branch-tail',
		'hoist-embedded-assignment',
		'identical-operands',
		'identity-map',
		'if-false',
		'import-order',
		'import-outside-guard',
		'invert-negated-if-else',

		'join-branch-call',
		'join-declaration-assignment',

		'join-single-use-local',
		'join-string-append',
		'jvm-short-circuit-inline-local-fn',
		'lambda-branching-body-braces',
		'listener-symmetry',
		'loop-bound-length-mismatch',
		'loop-guard',
		'malformed-noqa',

		'map-keys-lookup',
		'member-order',
		'misplaced-type-doc',
		'mixed-logical-parens',
		'modifier-order',
		'narrow-local-scope',
		'never-passed-parameter',
		'no-underscore-prefix',
		'node-kind-literal',
		'null-dereference',
		'nullable-switch-missing-null',
		'optional-param-shorthand',
		'oversized-type',
		'owned-types',
		'possible-null-dereference',
		'prefer-access-meta',
		'prefer-api-idiom',
		'prefer-array-contains',
		'prefer-array-literal',
		'prefer-array-pattern',
		'prefer-arrow-callback',
		'prefer-bind',
		'prefer-case-capture-pattern',
		'prefer-case-guard',
		'prefer-case-wildcard',
		'prefer-compare-function',
		'prefer-comprehension',
		'prefer-copy-method',
		'prefer-count',
		'prefer-distinct',
		'prefer-doc-comment',
		'prefer-enum-abstract',
		'prefer-exists',

		'prefer-final-class',
		'prefer-find',
		'prefer-for-in',
		'prefer-foreach',
		'prefer-helper',
		'prefer-if-expression-assignment',
		'prefer-if-expression-chain',
		'prefer-if-expression-return',
		'prefer-index-access',
		'prefer-interpolation',
		'prefer-intersection-type',
		'prefer-is-operator',
		'prefer-keyvalue-loop',
		'prefer-lambda-expression-body',
		'prefer-line-comment',
		'prefer-local-function',
		'prefer-lpad',
		'prefer-map',
		'prefer-map-literal',
		'prefer-map-type',
		'prefer-modulo-wrap',
		'prefer-null-coalescing',
		'prefer-null-guarded-loop',
		'prefer-range-loop',
		'prefer-safe-nav',
		'prefer-safe-nav-comparison',
		'prefer-single-pass',
		'prefer-split-part',
		'prefer-static-extension',
		'prefer-switch',
		'prefer-switch-expression',
		'prefer-switch-expression-assignment',
		'prefer-ternary-assignment',
		'prefer-ternary-expression',
		'prefer-ternary-return',
		'prefer-try-expression-assignment',
		'prefer-using-over-static-import',
		'prefer-value-loop',
		'range-comprehension-feeds-call',
		'redundant-ascription',
		'redundant-braces',
		'redundant-bypass-accessor',
		'redundant-case-body',
		'redundant-cast',
		'redundant-condcomp-parens',
		'redundant-else-after-return',
		'redundant-guarded-assignment',
		'redundant-if-before-while',
		'redundant-import',
		'redundant-is-check',
		'redundant-isvar',
		'redundant-lambda-wrapper',
		'redundant-map-iter-key',
		'redundant-meta-parens',
		'redundant-narrowing-copy',
		'redundant-null-coalescing',
		'redundant-parens',
		'redundant-property-access',
		'redundant-replace-loop',
		'redundant-this',
		'redundant-trailing-comma',
		'redundant-unchecked-cast',
		'redundant-void-return',
		'refusal-assert-ignores-message',
		'repeated-cast',
		'return-reassign-ternary',
		'self-assignment',

		'shadowing-local',
		'shadowing-parameter',
		'shorten-type-ref',
		'simplify-boolean-branch-assignment',
		'simplify-boolean-return-chain',
		'simplify-boolean-ternary',
		'simplify-negated-compound',
		'single-use-local-function',
		'split-var-declaration',
		'static-init-order',
		'string-literal-dup',
		'substr-negative-start',
		'tail-merge',
		'trigraph-in-string',
		'try-catch-null-guard',
		'typed-event-constant',
		'unchecked-nullable',
		'unguarded-nullable-deref',
		'unnecessary-block',
		'unnecessary-null-check',
		'unnecessary-safe-nav',

		'unresolved-type-name',
		'unstored-property',

		'unused-local',
		'unused-loop-binder',
		'while-true-condition',
		'zero-count-unparsed-fixture'
	];

	/** Every rule answers for a file of a part of a project what it answers for it in the whole one. */
	@:pin('control')
	@:killer('M-DUPCMP-TWINS-RUN-ONLY')
	@:killer('M-AVOID-REFLECTION-RUN-ONLY')
	@:killer('M-INLINE-VALUES-RUN-ONLY')
	@:killer('M-DEFAULT-ARG-RUN-ONLY')
	@:killer('M-DEFAULT-ARG-TIE-BY-ORDER')
	@:killer('M-READONLY-ARRAY-RUN-ONLY')
	@:killer('M-UNUSED-RETURN-RUN-ONLY')
	@:killer('M-EXISTING-TYPEDEF-RUN-ONLY')
	@:killer('M-SORTED-BY-PATH-UNSORTED')
	@:killer('M-TYPED-RULES-RUN-ONLY')
	@:killer('M-CASE-CONSTANTS-RUN-ONLY')
	@:killer('M-EMPTY-ARM-RUN-ONLY')
	@:killer('M-TOSTRING-RUN-ONLY')
	@:killer('M-UNUSED-TYPE-PROOF-RUN-ONLY')
	@:killer('M-CALLBACK-CENSUS-BY-READ-ORDER')
	@:killer('M-UNUSED-IMPORT-WILDCARD-RUN-ONLY')
	@:killer('M-TRIVIAL-GETTER-SOURCES-RUN-ONLY')
	@:killer('M-TRIVIAL-GETTER-INDEX-RUN-ONLY')
	@:killer('M-FINAL-FIELD-INTERFACE-RUN-ONLY')
	@:killer('M-UNNECESSARY-SWITCH-RUN-ONLY')
	@:killer('M-JOIN-OVERRIDE-RUN-ONLY')
	@:killer('M-EXTRACT-REPEATED-RUN-ONLY')
	@:killer('M-PRIVATE-SECONDARY-PROOF-RUN-ONLY')
	@:killer('M-EXISTING-TYPEDEF-FILE-IN-REASON')
	@:killer('M-STATIC-CONSTANT-RUN-ONLY')
	@:killer('M-FIELD-INIT-WRITES-RUN-ONLY')
	@:killer('M-MAP-AS-SET-RUN-ONLY')
	@:killer('M-JOIN-PUSHES-WRITES-RUN-ONLY')
	@:killer('M-MAP-EXISTS-RUN-ONLY')
	@:killer('M-MAX-PARAMS-RUN-ONLY')
	public function testALintOfAPartAnswersForItsFilesAsTheWholeLintDoes(): Void {
		final apart: Array<String> = [];
		for (project in PROJECTS) disagreements(project.files, project.rule, apart);
		for (cell in CrossScopeSoundnessTest.CELLS) disagreements(cellFiles(cell.decl, cell.grantee), cell.name, apart);
		Assert.equals('', apart.join('\n'));
	}

	/** Each project holds a finding of the rule it is there for, or its agreement would say nothing. */
	@:pin('guard')
	public function testEachProjectFiresItsRule(): Void {
		for (project in PROJECTS)
			Assert.isTrue(
				violationsOf(project.rule, project.files, project.files).length > 0,
				'${project.rule} reports nothing in the project written for it'
			);
	}

	/** A rule no project here fires is judged by no agreement above, so it is named: a new rule comes with a project or with a line. */
	@:pin('guard')
	public function testEveryRuleIsJudgedHereOrNamedAsUnreached(): Void {
		final fired: Array<String> = [];
		for (project in PROJECTS) fired.pushAllUnique(findings(project.files, project.files).map(ruleOf));
		for (cell in CrossScopeSoundnessTest.CELLS) {
			final files: Array<SourceEntry> = cellFiles(cell.decl, cell.grantee);
			fired.pushAllUnique(findings(files, files).map(ruleOf));
		}
		final silent: Array<String> = [
			for (check in Linter.builtins()) if (!(check is ScopeDependent) && !fired.contains(check.id())) check.id()
		];
		Assert.equals(
			'', silent.filter(id -> !UNREACHED.contains(id)).join(' '),
			'no project here fires '
			+ silent.filter(id -> !UNREACHED.contains(id)).join(' ')
			+ ': a rule that reads other files than the one it reports on needs a project that does, or `ScopeDependent`'
		);
		final reached: String = UNREACHED.filter(id -> !silent.contains(id)).join(' ');
		Assert.equals('', reached, 'named as unreached and fired by a project: $reached');
	}

	/** A fix that would have to write a file outside the run is not offered, and the finding says so. */
	@:pin('control')
	@:killer('M-READONLY-ARRAY-BEYOND-SILENT')
	@:killer('M-COP-OUTSIDE-SILENT')
	@:killer('M-DEFAULT-ARG-OUTSIDE-FIXED')
	public function testAFindingWhoseFixReachesOutsideThePartIsDeclined(): Void {
		for (project in PROJECTS) {
			final needs: Null<String> = project.needs;
			if (needs == null) continue;
			final files: Array<SourceEntry> = project.files;
			final whole: Array<Violation> = violationsOf(project.rule, files, files);
			Assert.isTrue(whole.exists(v -> v.declineReason == null), '${project.rule} fixes nothing in the whole project');
			final narrow: Array<Violation> = violationsOf(project.rule, files.filter(entry -> entry.file != needs), files);
			Assert.isTrue(
				narrow.exists(v -> (v.declineReason ?? '').indexOf(needs) != -1),
				'${project.rule} does not say its fix needs $needs, which the run does not cover'
			);
		}
	}

	/** A fix writes the files of the run alone: with a file it needs outside the run, the rule offers no edit of that file. */
	@:pin('control')
	@:killer('M-DEFAULT-ARG-PLAN-OUTSIDE')
	public function testNoFixWritesAFileOutsideThePart(): Void {
		for (project in PROJECTS) {
			final needs: Null<String> = project.needs;
			final check: Null<Check> = Linter.byId(project.rule);
			final cross: Null<CrossFileFix> = check is CrossFileFix ? cast check : null;
			if (needs == null || check == null || cross == null) continue;
			final part: Array<SourceEntry> = project.files.filter(entry -> entry.file != needs);
			final found: Array<Violation> = reported(check, part, project.files);
			final plugin: CachingGrammarPlugin = scoped(part, project.files);
			final written: Array<String> = [
				for (sets in cross.crossFileFix(part, found, plugin, CheckFixture.index(part, plugin))) for (slice in sets) slice.file
			];
			Assert.same([], written.filter(file -> !part.exists(entry -> entry.file == file)), '${project.rule} writes outside the run');
		}
	}

	/** A fix writes into a file of a part what it writes there in the whole project, unless the part's finding says why it cannot. */
	@:pin('control')
	@:killer('M-EMPTY-ARM-FIX-RUN-ONLY')
	@:killer('M-TOSTRING-FIX-RUN-ONLY')
	@:killer('M-MAP-EXISTS-FIX-RUN-ONLY')
	@:killer('M-MAP-AS-SET-FIX-RUN-ONLY')
	@:killer('M-EXISTING-TYPEDEF-FIX-RUN-ONLY')
	public function testAFixOfAPartWritesWhatTheWholeProjectsFixDoes(): Void {
		final apart: Array<String> = [];
		for (project in PROJECTS) {
			final files: Array<SourceEntry> = project.files;
			final found: Array<Violation> = violationsOf(project.rule, files, files);

			for (mask in 1...(1 << files.length) - 1) {
				final part: Array<SourceEntry> = [ for (i => entry in files) if ((mask & (1 << i)) != 0) entry ];
				if (declinesMore(violationsOf(project.rule, part, files), found)) continue;
				final label: String = '${project.rule}, ${part.map(entry -> entry.file).join(' + ')} alone';
				final narrow: Array<String> = fixed(project.rule, part, files, part);
				final expected: Array<String> = fixed(project.rule, files, files, part);
				for (row in narrow) if (!expected.contains(row)) apart.push('$label writes $row');
				for (row in expected) if (!narrow.contains(row)) apart.push('$label leaves $row');
			}
		}
		Assert.equals('', apart.join('\n'));
	}

	/** A fix that finds its sites again finds them by the project: a finding the project refuses gets no edit, whoever hands it over. */
	@:pin('control')
	@:killer('M-UNNECESSARY-SWITCH-FIX-RUN-ONLY')
	@:killer('M-JOIN-OVERRIDE-FIX-RUN-ONLY')
	public function testAFixRefusesAFindingTheProjectRefuses(): Void {
		for (project in PROJECTS) if (REJUDGED.contains(project.rule)) for (entry in project.files) {
			final check: Null<Check> = Linter.byId(project.rule);
			if (check == null) continue;
			final unaware: Array<Violation> = judged(check, [entry], new CachingGrammarPlugin(new HaxeQueryPlugin()));
			if (unaware.length == 0) continue;
			Assert.isTrue(
				unaware.length > reported(check, [entry], project.files).length,
				'${project.rule} finds nothing in ${entry.file} that the project refuses'
			);
			Assert.same(
				fixed(project.rule, project.files, project.files, [entry]), written(check, [entry], project.files, unaware), project.rule
			);
		}
	}

	/** Adds to `out` each finding a lint of a part of `files` has and the whole lint has not, or the reverse, for a file of that part. */
	private function disagreements(files: Array<SourceEntry>, name: String, out: Array<String>): Void {
		final whole: Array<String> = findings(files, files);
		for (mask in 1...(1 << files.length) - 1) {
			final part: Array<SourceEntry> = [ for (i => entry in files) if ((mask & (1 << i)) != 0) entry ];
			final label: String = '$name, ${part.map(entry -> entry.file).join(' + ')} alone';
			final narrow: Array<String> = findings(part, files);
			final expected: Array<String> = whole.filter(row -> part.exists(entry -> row.indexOf('|${entry.file}|') != -1));
			for (row in narrow) if (!expected.contains(row)) out.push('$label adds $row');
			for (row in expected) if (!narrow.contains(row)) out.push('$label misses $row');
		}
	}

	/** What the builtin rules that do not declare themselves scope-dependent report over `run`, the rest of `project` being its roots. */
	private function findings(run: Array<SourceEntry>, project: Array<SourceEntry>): Array<String> {
		return [
			for (check in Linter.builtins())
				if (!(check is ScopeDependent))
					for (v in reported(check, run, project)) '${v.rule}|${v.file}|${v.span?.from}|${v.severity}|${v.message}'
		];
	}

	private function violationsOf(rule: String, run: Array<SourceEntry>, project: Array<SourceEntry>): Array<Violation> {
		final check: Null<Check> = Linter.byId(rule);
		return check == null ? [] : reported(check, run, project);
	}

	/** What `check` reports over `run`, the rest of `project` being its declared roots. */
	private function reported(check: Check, run: Array<SourceEntry>, project: Array<SourceEntry>): Array<Violation> {
		return judged(check, run, scoped(run, project));
	}

	private function judged(check: Check, run: Array<SourceEntry>, plugin: CachingGrammarPlugin): Array<Violation> {
		final config: LintConfig = LintConfig.parse(CONFIG);
		return CheckFixture.violationsIn(check, run, plugin, _ -> config);
	}

	/** What `check` writes over `run` for `found`, the rest of `project` being its declared roots: one row per edit. */
	private function written(check: Check, run: Array<SourceEntry>, project: Array<SourceEntry>, found: Array<Violation>): Array<String> {
		final plugin: CachingGrammarPlugin = scoped(run, project);
		final index: SymbolIndex = CheckFixture.index(run, plugin);
		final own: Array<CrossFileEdits> = [
			for (entry in run) { file: entry.file, edits: check.fix(entry.source, found.filter(v -> v.file == entry.file), plugin, index) }
		];
		final cross: Null<CrossFileFix> = check is CrossFileFix ? cast check : null;
		final sets: Array<Array<CrossFileEdits>> = cross?.crossFileFix(run, found, plugin, index) ?? [];
		return [
			for (slices in [own].concat(sets))
				for (slice in slices)
					for (edit in slice.edits) '|${slice.file}|${edit.span.from}-${edit.span.to}|${edit.text}'
		];
	}

	/** What a run of `rule` over `run` writes into the files of `part` for its findings in them, the rest of `project` being its roots. */
	private function fixed(rule: String, run: Array<SourceEntry>, project: Array<SourceEntry>, part: Array<SourceEntry>): Array<String> {
		final check: Null<Check> = Linter.byId(rule);
		if (check == null) return [];
		final found: Array<Violation> = reported(check, run, project).filter(v -> part.exists(entry -> entry.file == v.file));
		return written(check, run, project, found).filter(row -> part.exists(entry -> row.startsWith('|${entry.file}|')));
	}

	private static function at(name: String, source: String): SourceEntry {
		return { file: 'pkg/$name.hx', source: 'package pkg;\n\n$source\n' };
	}

	private static function ruleOf(row: String): String {
		return row.substring(0, row.indexOf('|'));
	}

	private static function cellFiles(decl: String, grantee: String): Array<SourceEntry> {
		return [{ file: 'pkg/A.hx', source: decl }, { file: 'pkg/B.hx', source: grantee }];
	}

	/** A run over `run` whose declared roots hold the rest of `project`. */
	private static function scoped(run: Array<SourceEntry>, project: Array<SourceEntry>): CachingGrammarPlugin {
		// a file of a root is spelled from the root, not as the run spells its own
		final rest: Array<SourceEntry> = [
			for (entry in project) if (!run.contains(entry)) { file: FileIdentity.spelled(entry.file), source: entry.source }
		];
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.setResolutionScope({
			declared: true,
			sources: () -> {
				report: run,
				projectRoots: rest,
				library: new LibrarySources(rest),
				rootsMatched: true,
				rootsAllMatched: true
			}
		});
		return plugin;
	}

	/** Whether `narrow` declines a finding that `whole` holds and fixes: its fix reaches a file the part does not cover. */
	private static function declinesMore(narrow: Array<Violation>, whole: Array<Violation>): Bool {
		return narrow.exists(v ->
			v.declineReason != null
			&& whole.exists(w -> w.file == v.file && w.span?.from == v.span?.from && w.message == v.message && w.declineReason == null)
		);
	}

}
