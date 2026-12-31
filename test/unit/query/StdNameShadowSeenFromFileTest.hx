package unit.query;

import anyparse.check.SourceEntry;
import anyparse.check.common.loops.UnusedLoopBinder;
import anyparse.check.haxe.loops.PreferMap;
import anyparse.query.CanonicalEdit;
import unit.CheckFixture;
import unit.cli.CliFixture;

/**
 * A project type sharing a std name takes that name only in a file it is visible from: a rule reading `Array` in another file
 * reads the std's own.
 */
class StdNameShadowSeenFromFileTest extends Test {

	/** A file of another package: it does not see the class `x.Array`. */
	private static final FOREIGN: String = 'y/Use.hx';

	private static final ARRAY: String = 'package x;\n\nclass Array<T> {}\n';
	private static final NAMESAKE: String = 'x/Array.hx';

	@:pin('control')
	@:killer('M-STD-NAME-SHADOW-PROJECT-WIDE')
	public function testANamesakeOfAForeignPackageIsNotSeen(): Void {
		Assert.equals(1, mapped(FOREIGN, 'package y;'));
	}

	@:pin('control')
	@:killer('M-STD-NAME-SHADOW-PROJECT-WIDE')
	public function testALoopOverAFieldDropsItsUnreadKey(): Void {
		Assert.equals(looped('package y;', 't'), loopFixed(FOREIGN, 'package y;'));
	}

	@:pin('control')
	@:killer('M-STD-NAME-SHADOW-BOUND-UNSEEN')
	public function testANamesakeOfThePackageOrAParentIsSeen(): Void {
		assertSeen('x/Use.hx', 'package x;');
		assertSeen('x/sub/Use.hx', 'package x.sub;');
	}

	@:pin('control')
	@:killer('M-STD-NAME-SHADOW-BOUND-UNSEEN')
	public function testAnImportedNamesakeIsSeen(): Void {
		assertSeen(FOREIGN, 'package y;\n\nimport x.Array;');
		assertSeen(FOREIGN, 'package y;\n\nimport x.*;');
		assertSeen(FOREIGN, 'package y;\n\nusing x.Array;');
	}

	@:pin('control')
	@:killer('M-STD-NAME-SHADOW-BOUND-UNSEEN')
	public function testANamesakeAnAmbientImportBringsIsSeen(): Void {
		#if (sys || nodejs)
		final root: String = CliFixture.writeTree('apq_std_shadow', [
			{ name: NAMESAKE, source: ARRAY },
			{ name: FOREIGN, source: mapping('package y;') },
			{ name: 'y/import.hx', source: 'import x.Array;\n' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(root), () -> {
			Assert.equals(0, found(['$root/$FOREIGN' => mapping('package y;'), '$root/$NAMESAKE' => ARRAY]));
		});
		#else
		Assert.pass('no file system');
		#end
	}

	@:pin('control')
	@:killer('M-STD-NAME-SHADOW-BOUND-UNSEEN')
	public function testANamesakeOfTheModuleIsSeen(): Void {
		assertSeen(FOREIGN, 'package y;\n\nclass Array<T> {}');
	}

	@:pin('control')
	@:killer('M-STD-NAME-SHADOW-BRANCH-UNSEEN')
	public function testANamesakeOfOneConditionalBranchIsSeen(): Void {
		assertSeen(FOREIGN, 'package y;\n\n#if flash\nimport x.Array;\n#end');
	}

	/** What a package the run did not read declares is not known. */
	@:pin('control')
	@:killer('M-STD-NAME-SHADOW-UNLISTED-UNSEEN')
	public function testAWildcardOverAnUnreadPackageMayBringANamesake(): Void {
		assertSeen(FOREIGN, 'package y;\n\nimport z.*;');
	}

	/**
	 * The array an abstract is made from is written in the abstract's module: whether it is the std's is asked from there.
	 */
	@:pin('control')
	@:killer('M-EF-ARRAY-WRITER-IS-THE-READER')
	public function testAnAbstractWritesItsArrayWhereItIsDeclared(): Void {
		final src: String = 'package y;\n\nclass Use {\n\n\tstatic function f(xs: Array<Int>): Void {\n'
			+ '\t\tfinal d: h.Cells = [for (x in xs) new h.Cells.Sub(x)];\n\t}\n\n}\n';
		final cells: String = '\n\nabstract Cells(Array<Own>) from Array<Own> {}\n\nclass Own {\n\n\tpublic function new(a: Int) {}\n\n'
			+ '}\n\nclass Sub extends Own {}\n';
		Assert.equals(0, found([FOREIGN => src, NAMESAKE => ARRAY, 'h/Cells.hx' => 'package h;$cells']), 'elements of another type');
		Assert.equals(1, found([
			FOREIGN => src,
			NAMESAKE => ARRAY,
			'h/Cells.hx' => 'package h;\n\nimport x.Array;$cells'
		]), 'an array not known to be the std\'s says nothing of its elements');
	}

	/**
	 * A field of another file may be written as a type this file does not see, on one build alone too: the namesake counts there.
	 */
	@:pin('control')
	@:killer('M-STD-NAME-WRITER-ALWAYS-THE-FILE')
	public function testATypeAMemberOfAnotherFileWritesKeepsTheVeto(): Void {
		final src: String = 'package y;\n\nclass Use {\n\n\tstatic function f(h: w.Holder): Void {\n\t\th.items[0];\n\t}\n\n}\n';
		final element: (String, Array<SourceEntry>) -> Null<String> = (head, others) -> {
			final holder: String = 'package w;\n\n$head\n\nclass Holder {\n\n\tpublic final items: Array<Int> = [];\n\n}\n';
			return ValueDoorsTest.typedIn(src, FOREIGN, [{ file: 'w/Holder.hx', source: holder }].concat(
				others
			), 'IndexAccess', 'h.items[0]')
				.source;
		};
		final namesake: SourceEntry = { file: NAMESAKE, source: ARRAY };
		Assert.equals('Int', element('', []), 'the std\'s array');
		Assert.isNull(element('import x.Array;', [namesake]), 'the project\'s, imported');
		Assert.isNull(element('#if foo\nimport x.Array;\n#end', [namesake]), 'the project\'s on one build');
	}

	/** Neither rule reads `Array` as the std's in the file `path` headed by `head`, where the project's `x.Array` is visible. */
	private function assertSeen(path: String, head: String): Void {
		Assert.equals(0, mapped(path, head), head);
		Assert.equals(looped(head, '_ => t'), loopFixed(path, head));
	}

	/** How many comprehensions `PreferMap` reports in the file `path` headed by `head`. */
	private static function mapped(path: String, head: String): Int {
		return found([path => mapping(head), NAMESAKE => ARRAY]);
	}

	/** How many comprehensions `PreferMap` reports over `files`, text by path. */
	private static function found(files: Map<String, String>): Int {
		return CheckFixture.violationsIn(new PreferMap(), [ for (path => text in files) { file: path, source: text } ]).length;
	}

	/** The file `path` headed by `head`, its loop over an array field with an unread key, as `UnusedLoopBinder` rewrites it. */
	private static function loopFixed(path: String, head: String): String {
		final src: String = looped(head, 'i => t');
		return CanonicalEdit.applyEdits(
			src, CheckFixture.fixRun(new UnusedLoopBinder(), [{ file: path, source: src }, { file: NAMESAKE, source: ARRAY }], path).edits
		);
	}

	private static function looped(head: String, binder: String): String {
		return
			'$head\n\nclass Use {\n\n\tprivate final _textures: Array<Dynamic> = [];\n\n\tpublic function f(): Void {\n\t\tfor ($binder in '
				+ '_textures) trace(t);\n\t}\n\n}\n';
	}

	private static function mapping(head: String): String {
		return '$head\n\nclass Use {\n\n\tstatic function f(xs: Array<Int>): Void {\n\t\tfinal d: Array<Own> = [for (x in xs) new Own(x)];'
			+ '\n\t}\n\n}\n\nclass Own {\n\n\tpublic function new(a: Int) {}\n\n}\n';
	}

}
