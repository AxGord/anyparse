package unit.check.common.members;

import anyparse.query.Cli;
import unit.cli.CliFixture;
#if (sys || nodejs)
import anyparse.check.haxe.oracle.CompilerOracle;
import sys.io.File;
#end

using StringTools;

/** One rule run over the scratch project: its sources and the rule's options. */
private typedef NarrowingRun = {

	final rule: String;
	final base: String;

	@:optional
	final outer: String;

	@:optional
	final options: String;

	@:optional
	final inner: String;

	@:optional
	final roots: String;

}

/** A run with the declaration the outside file names, as `src/Base.hx` keeps it, and the other one as the rule rewrites it. */
private typedef NarrowingCase = NarrowingRun & { final kept: String; final narrowed: String; }

/** `src/Base.hx` after a run, and everything the run printed. */
private typedef NarrowingResult = { final text: String; final said: String; }

/**
 * A fix that narrows what other code may do with a declaration (`inline`, `final`, a narrower access, a read-only type) reads
 * the lint scope and the declared `resolutionRoots`. A project source outside both may override, write or extend the
 * declaration, and no configured build compiles it, so a fix it breaks looks verified. Each rule runs over a project whose
 * `tools/Outer.hx` lies outside the only root: the declaration that file names keeps its form, the one it does not name is
 * narrowed in the same run.
 */
class NarrowingOutsideReadScopeTest extends Test {

	#if (sys || nodejs)
	private static final HOOKS: String = 'class Base {\n\n\tpublic function new() {\n\t\treadAttr();\n\t\treadNode();\n\t}\n\n'
		+ '\tprivate function readAttr():Void {}\n\n\tprivate function readNode():Void {}\n\n}\n';
	#end

	@:pin('control')
	@:killer('M-NARROW-INLINE-UNMARKED')
	@:killer('M-NARROW-RISKY-UNGATED')
	public function testAnOutsideOverrideKeepsTheMethodOutOfLine(): Void {
		check({
			rule: 'prefer-inline',
			base: HOOKS,
			outer: 'class Outer extends Base {\n\toverride function readAttr():Void trace(1);\n}\n',
			kept: 'private function readAttr',
			narrowed: 'private inline function readNode'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-FINAL-FIELD-UNMARKED')
	public function testAnOutsideWriteKeepsThePublicFieldVar(): Void {
		check({
			rule: 'prefer-final-public-field',
			base: 'class Base {\n\n\tpublic var cfg:Int;\n\n\tpublic var free:Int;\n\n\tpublic function new() {\n\t\tcfg = 1;\n'
			+ '\t\tfree = 1;\n\t}\n\n}\n',
			outer: 'class Outer {\n\tstatic function main() new Base().cfg = 2;\n}\n',
			kept: 'public var cfg:Int',
			narrowed: 'public final free:Int'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-FINAL-FIELD-UNMARKED')
	public function testAnOutsideWriteKeepsThePrivateFieldVar(): Void {
		check({
			rule: 'prefer-final-field',
			base: 'class Base {\n\n\tprivate var _seen:Int = 0;\n\n\tprivate var _free:Int = 0;\n\n\tpublic function new() {\n'
			+ '\t\ttrace(_seen + _free);\n\t}\n\n}\n',
			outer: 'class Outer extends Base {\n\tfunction mark() _seen = 2;\n}\n',
			kept: 'private var _seen',
			narrowed: 'private final _free'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-READ-ONLY-UNMARKED')
	public function testAnOutsideWriteKeepsThePublicFieldWritable(): Void {
		check({
			rule: 'prefer-read-only-field',
			base: 'class Base {\n\n\tpublic var counter:Int = 0;\n\n\tpublic var free:Int = 0;\n\n\tpublic function new() {}\n\n'
			+ '\tpublic function run():Void {\n\t\tcounter++;\n\t\tfree++;\n\t}\n\n}\n',
			outer: 'class Outer {\n\tstatic function main() new Base().counter = 5;\n}\n',
			kept: 'public var counter:Int',
			narrowed: 'public var free(default, null):Int'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-PRIVATIZE-UNMARKED')
	public function testAnOutsideReadKeepsTheUnderscoredFieldPublicAndNamed(): Void {
		check({
			rule: 'naming',
			base: 'class Base {\n\n\tpublic var _count:Int = 0;\n\n\tpublic var _free:Int = 0;\n\n\tpublic function new() {\n'
			+ '\t\t_count++;\n\t\t_free++;\n\t}\n\n}\n',
			outer: 'class Outer {\n\tstatic function main() trace(new Base()._count);\n}\n',
			kept: 'public var _count:Int',
			narrowed: 'private var _free:Int'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-TYPEDEF-UNMARKED')
	public function testAnOutsideWriteKeepsTheTypedefFieldVar(): Void {
		check({
			rule: 'prefer-final-typedef-fields',
			base: 'typedef Point = {var px:Int;}\n\ntypedef Size = {var width:Int;}\n\nclass Base {\n\n\tpublic function new() {}\n\n'
			+ '\tpublic function sum(p:Point, s:Size):Int {\n\t\treturn p.px + s.width;\n\t}\n\n}\n',
			outer: 'class Outer {\n\tstatic function move(p:Base.Point) p.px = 3;\n}\n',
			kept: 'var px:Int',
			narrowed: 'final width:Int'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-FINAL-CLASS-UNMARKED')
	public function testAnOutsideSubclassKeepsTheClassOpen(): Void {
		check({
			rule: 'prefer-final-class',
			options: '"closedWorld": true',
			base: 'class Free {}\n\nclass Base {\n\n\tpublic function new() {}\n\n}\n',
			outer: 'class Outer extends Base {}\n',
			kept: '\nclass Base',
			narrowed: 'final class Free'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-ARRAY-UNMARKED')
	public function testAnOutsidePushKeepsTheArrayMutable(): Void {
		check({
			rule: 'prefer-read-only-array',
			options: '"closedWorld": true',
			base: 'class Base {\n\n\tpublic final items:Array<Int> = [1, 2];\n\n\tpublic final free:Array<Int> = [1, 2];\n\n'
			+ '\tpublic function new() {}\n\n\tpublic function sum():Int {\n\t\treturn items.length + free.length;\n\t}\n\n}\n',
			outer: 'class Outer {\n\tstatic function main() new Base().items.push(3);\n}\n',
			kept: 'items:Array<Int>',
			narrowed: 'free:ReadOnlyArray<Int>'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-PRIVATE-TYPE-UNMARKED')
	public function testAnOutsideUseKeepsTheSecondaryTypePublic(): Void {
		check({
			rule: 'prefer-private-secondary-type',
			base: 'class Base {\n\n\tpublic function new() {}\n\n\tpublic function sum(p:OuterShape, s:FreeShape):Int {\n'
			+ '\t\treturn p.px + s.width;\n\t}\n\n}\n\ntypedef OuterShape = {var px:Int;}\n\ntypedef FreeShape = {var width:Int;}\n',
			outer: 'class Outer {\n\tstatic function move(p:Base.OuterShape) trace(p);\n}\n',
			kept: '\ntypedef OuterShape',
			narrowed: 'private typedef FreeShape'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-UNSTORED-UNMARKED')
	public function testAnOutsideReadKeepsThePropertyReadable(): Void {
		final property: (String) -> String = name ->
			'\tpublic var $name(default, set):Int;\n\n\tprivate function set_$name(v:Int):Int {\n\t\ttrace(v);\n\t\treturn v;\n\t}\n\n';
		check({
			rule: 'unstored-property',
			base: 'class Base {\n\n${property('shownDepth')}${property('free')}\tpublic function new() {}\n\n}\n',
			outer: 'class Outer {\n\tstatic function main() trace(new Base().shownDepth);\n}\n',
			kept: 'shownDepth(default, set)',
			narrowed: 'free(never, set)'
		});
	}

	/** An empty body beside an overridden empty one is a hook of a template-method base: the next subclass overrides it. */
	@:pin('control')
	@:killer('M-INLINE-SIBLING-HOOK-IGNORED')
	public function testAnEmptyHookBesideAnOverriddenOneStaysOverridable(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) return;
		final hooked: String = 'class Inner extends Base {\n\toverride function readNode():Void trace(1);\n}\n';
		Assert.equals(HOOKS, fixed({ rule: 'prefer-inline', base: HOOKS, inner: hooked }).text);
		final plain: String = fixed({ rule: 'prefer-inline', base: HOOKS, inner: 'class Inner extends Base {}\n' }).text;
		Assert.isTrue(
			plain.contains('private inline function readAttr'), 'a subtype overriding no hook leaves both to be inlined:\n$plain'
		);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The overridden empty method marks the class whether or not it could be inlined itself. */
	@:pin('control')
	@:killer('M-INLINE-HOOK-FILTERED')
	public function testAnOverriddenHookThatIsNoCandidateKeepsItsSiblingOverridable(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) return;
		final hooked: String = 'class Inner extends Base {\n\toverride function readNode():Void trace(1);\n}\n';
		final shapes: Map<String, String> = [
			'retained' => HOOKS.replace('private function readNode', '@:keep\n\tprivate function readNode'),
			'read as a value' => HOOKS.replace('\t\treadNode();', '\t\tfinal f = readNode;\n\t\tf();'),
			'itself an override' => 'class Base extends Root {\n\n\toverride function readNode():Void {}\n\n'
				+ '\tprivate function readAttr():Void {}\n\n}\n\nclass Root {\n\n\tpublic function new() {\n'
				+ '\t\treadNode();\n\t}\n\n\tprivate function readNode():Void {}\n\n}\n'
		];
		for (shape => base in shapes) Assert.equals(base, fixed({ rule: 'prefer-inline', base: base, inner: hooked }).text, shape);
		#else
		Assert.pass('non-sys target');
		#end
	}

	@:pin('control')
	@:killer('M-NARROW-GETTER-UNMARKED')
	public function testAnOutsideOverrideKeepsTheAccessor(): Void {
		check({
			rule: 'trivial-getter',
			base: accessorBase(),
			outer: 'class Outer extends Base {\n\toverride function get_shown():Int return 5;\n}\n',
			kept: 'shown(get, never)',
			narrowed: 'free(default, null)'
		});
	}

	/** The collapse of a getter whose backing field a subclass in the run reads is one edit set over both files. */
	@:pin('control')
	@:killer('M-NARROW-CROSS-FILE-UNGATED')
	@:killer('M-NARROW-CROSS-FILE-SILENT')
	public function testAnOutsideOverrideKeepsTheAccessorOfACrossFileCollapse(): Void {
		check({
			rule: 'trivial-getter',
			base: accessorBase(),
			inner: 'class Inner extends Base {\n\n\tpublic function sum():Int {\n\t\ttrace(_free);\n\t\treturn _shown;\n\t}\n\n}\n',
			outer: 'class Outer extends Base {\n\toverride function get_shown():Int return 5;\n}\n',
			kept: 'shown(get, never)',
			narrowed: 'free(default, null)'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-STATIC-UNMARKED')
	@:killer('M-NARROW-SAFE-PASS-UNGATED')
	public function testAnOutsideReadKeepsTheConstantOnTheInstance(): Void {
		check({
			rule: 'static-constant',
			base: 'class Base {\n\n\tprivate final _limit:Int = 5;\n\n\tprivate final _free:Int = 6;\n\n\tpublic function new() {\n'
			+ '\t\ttrace(_limit + _free);\n\t}\n\n}\n',
			outer: 'class Outer extends Base {\n\tfunction read(o:Outer) return o._limit;\n}\n',
			kept: 'private final _limit',
			narrowed: 'private static final _free'
		});
	}

	/** Without a declared root nothing says where the project ends, so a file beside the lint scope withholds nothing. */
	@:pin('control')
	@:killer('M-NARROW-NO-BOUNDARY-IGNORED')
	public function testAProjectDeclaringNoRootsHasNoUnreadFile(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) return;
		final run: NarrowingResult = fixed({
			rule: 'prefer-inline',
			base: HOOKS,
			outer: 'class Outer extends Base {\n\toverride function readAttr():Void trace(1);\n}\n',
			roots: ''
		});
		Assert.isTrue(run.text.contains('private inline function readAttr'), run.text + run.said);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** An outside call keeps a method's parameter; a constructor's stays fixable, as its name is the keyword of every construction. */
	@:pin('control')
	@:killer('M-NARROW-ARRAY-UNMARKED')
	@:killer('M-NARROW-CONSTRUCTOR-MARKED')
	public function testAnOutsideCallKeepsTheArrayParameter(): Void {
		check({
			rule: 'prefer-read-only-array',
			options: '"closedWorld": true',
			base: 'class Base {\n\n\tpublic function new(seeds:Array<Int>) {\n\t\ttrace(seeds.length);\n\t}\n\n'
			+ '\tpublic function total(xs:Array<Int>):Int {\n\t\treturn xs.length;\n\t}\n\n}\n',
			outer: 'class Outer extends Base {\n\toverride function total(xs:Array<Int>):Int return xs.push(1);\n'
			+ '\tstatic function main() new Outer([1]);\n}\n',
			kept: 'total(xs:Array<Int>)',
			narrowed: 'new(seeds:ReadOnlyArray<Int>)'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-ARRAY-UNMARKED')
	public function testAnOutsidePushKeepsTheTypedefFieldArray(): Void {
		check({
			rule: 'prefer-read-only-array',
			options: '"closedWorld": true',
			base: 'typedef Bag = {final items:Array<Int>;}\n\ntypedef Box = {final free:Array<Int>;}\n\nclass Base {\n\n\tpublic function '
			+ 'new() {}\n\n\tpublic function sum(b:Bag, x:Box):Int {\n\t\treturn b.items.length + x.free.length;\n\t}\n\n}\n',
			outer: 'class Outer {\n\tstatic function push(b:Base.Bag) b.items.push(3);\n}\n',
			kept: 'final items:Array<Int>',
			narrowed: 'final free:ReadOnlyArray<Int>'
		});
	}

	@:pin('control')
	@:killer('M-NARROW-ARRAY-UNMARKED')
	public function testAnOutsideImplementationKeepsTheCallbackOfAnInterfaceMethod(): Void {
		check({
			rule: 'prefer-read-only-array',
			options: '"closedWorld": true',
			base: 'interface Source {\n\n\tfunction each(done:(list:Array<Int>) -> Void):Void;\n\n'
			+ '\tfunction every(done:(list:Array<Int>) -> Void):Void;\n\n}\n\nclass Base {}\n',
			outer: 'abstract class Outer implements Base.Source {\n\tpublic function each(done:(list:Array<Int>) -> Void):Void done([1]);\n'
			+ '}\n',
			kept: 'each(done:(list:Array<Int>) -> Void)',
			narrowed: 'every(done:(list:ReadOnlyArray<Int>) -> Void)'
		});
	}

	/** No subclass overrides a static method, so an empty one beside the hooks is still inlined. */
	@:pin('control')
	@:killer('M-INLINE-STATIC-HOOK')
	public function testAnEmptyStaticBesideTheHooksIsInlined(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) return;
		final text: String = fixed({
			rule: 'prefer-inline',
			base: 'class Base {\n\n\tpublic function new() {\n\t\treset();\n\t\treadAttr();\n\t\treadNode();\n\t}\n\n\tprivate function '
			+ 'readAttr():Void {}\n\n\tprivate function readNode():Void {}\n\n\tprivate static function reset():Void {}\n\n}\n',
			inner: 'class Inner extends Base {\n\toverride function readNode():Void trace(1);\n}\n'
		}).text;
		Assert.isTrue(text.contains('private static inline function reset') || text.contains('private inline static function reset'), text);
		Assert.isTrue(text.contains('private function readAttr'), text);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A subclass declaring its own constructor overrides no hook, so an empty constructor marks no template-method base. */
	@:pin('control')
	@:killer('M-INLINE-CONSTRUCTOR-HOOK')
	public function testAnEmptyConstructorIsNoHook(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) return;
		final text: String = fixed({
			rule: 'prefer-inline',
			base: 'class Base {\n\n\tpublic function new() {}\n\n\tprivate function readAttr():Void {}\n\n}\n',
			inner: 'class Inner extends Base {\n\tpublic function new() {\n\t\tsuper();\n\t\ttrace(1);\n\t}\n}\n'
		}).text;
		Assert.isTrue(text.contains('private inline function readAttr'), text);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A linted file under no project names no directory; the project of the other files is still read, wherever the run stands. */
	@:pin('control')
	@:killer('M-NARROW-LOOSE-FILE-CLAIMS-CWD')
	public function testALooseFileBesideTheProjectHidesNoOutsideFile(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) return;
		final loose: String = CliFixture.writeTree('narrowingloose', [{ name: 'Free.hx', source: 'class Free {}\n' }]);
		final project: String = CliFixture.writeTree('narrowing', [
			{ name: 'src/Base.hx', source: HOOKS },
			{ name: 'tools/Outer.hx', source: 'class Outer extends Base {\n\toverride function readAttr():Void trace(1);\n}\n' },
			{ name: 'apq.json', source: '{"resolutionRoots": ["src"]}' }
		]);
		CliFixture.inDir(project, ['lint', '$loose/Free.hx', 'src', '--fix', '--rule', 'prefer-inline']);
		final text: String = File.getContent('$project/src/Base.hx');
		CliFixture.removeDir(loose);
		CliFixture.removeDir(project);
		Assert.isTrue(text.contains('private function readAttr'), text);
		Assert.isTrue(text.contains('private inline function readNode'), text);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** Run `c.rule` over the project and expect the declaration `tools/Outer.hx` names kept, with the file named in why. */
	private function check(c: NarrowingCase): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) return;
		final run: NarrowingResult = fixed(c);
		Assert.isTrue(run.text.contains(c.kept), '${c.rule} narrowed what tools/Outer.hx uses:\n${run.text}');
		Assert.isTrue(run.text.contains(c.narrowed), '${c.rule} must still fix what no outside file names:\n${run.text}\n${run.said}');
		Assert.isTrue(run.said.contains('tools/Outer.hx'), 'the decline names the file:\n${run.said}');
		Assert.isTrue(run.said.contains('resolutionRoots'), 'the decline names the remedy:\n${run.said}');
		#else
		Assert.pass('non-sys target');
		#end
	}

	#if (sys || nodejs)
	/** `src/Base.hx` after `lint src --fix --rule <rule>` in a project whose only resolution root is `src`, and what the run said. */
	private function fixed(c: NarrowingRun): NarrowingResult {
		final files: Array<{ name: String, source: String }> = [
			{ name: 'src/Base.hx', source: c.base },
			{ name: 'tools/Outer.hx', source: c.outer ?? 'class Outer {}\n' },
			{ name: 'check.hxml', source: '-cp src\nBase\n' },
			{
				name: 'apq.json',
				source: '{"compilerOracle": "check.hxml", "compilerOracleServer": false, "resolutionRoots": [${c.roots ?? '"src"'}], '
					+ '"rules": {"${c.rule}": {${c.options ?? ''}}}}'
			}
		];
		final inner: Null<String> = c.inner;
		if (inner != null) files.push({ name: 'src/Inner.hx', source: inner });
		final dir: String = CliFixture.writeTree('narrowing', files);
		var said: String = '';
		final out: String = CliFixture.captureStdout(() -> {
			said = CliFixture.captureStderr(() -> Cli.run(['lint', '$dir/src', '--fix', '--rule', c.rule]));
		});
		final text: String = File.getContent('$dir/src/Base.hx');
		CliFixture.removeDir(dir);
		return { text: text, said: out + said };
	}

	/** Whether the host runs a compiler; a case without one passes with a note. */
	private function oracleWorks(): Bool {
		final dir: String = CliFixture.writeTree('narrowingoracle', [
			{ name: 'Base.hx', source: 'class Base {}\n' },
			{ name: 'check.hxml', source: '-cp .\nBase\n' }
		]);
		final works: Bool = CompilerOracle.typecheck('check.hxml', dir).match(Confirmed);
		CliFixture.removeDir(dir);
		if (!works) Assert.pass('haxe unavailable — skipped');
		return works;
	}
	#end

	private static function accessorBase(): String {
		final property: (String) -> String = name -> '\tpublic var $name(get, never):Int;\n\n\tprivate var _$name:Int = 1;\n\n';
		final getter: (String) -> String = name -> '\tprivate function get_$name():Int\n\t\treturn _$name;\n\n';
		return
			'class Base {\n\n${property('shown')}${property('free')}\tpublic function new() {}\n\n${getter('shown')}${getter('free')}}\n';
	}

}
