package unit.check.common.members;

import anyparse.check.common.members.ModuleTypeOrder;

/**
 * The `module-type-order` fix over a module `p.C` that imports a static of one of its own types. A build macro run on a type
 * above that owner makes the compiler resolve the import before the owner has its fields, so a reorder that puts one there
 * is withheld with its reason; every other shape is still moved.
 */
@:nullSafety(Strict) final class ModuleTypeOrderSelfImportTest extends Test {

	private static inline final MAIN_FIRST: String = '{"rules":{"module-type-order":{"mainType":"first"}}}';
	private static inline final BUILD: String = '@:build(B.build())\n';
	private static inline final IMPORT: String = 'import p.C.D;';
	private static inline final MAIN: String = 'class C {\n\n\tpublic static final D: String = \'d\';\n\n}\n';
	private static inline final HELPER: String = 'private class R {\n\n\tfinal d: String = D;\n\n}\n';
	private static inline final AFTER_CLASS: String = '{"rules":{"module-type-order":{"afterMainKinds":["class"]}}}';

	/** Main type and helper both built: the helper stays below, and the reason names both types. */
	@:killer('M-MTO-EARLY-BUILT-MOVES')
	@:pin('control')
	public function testABuiltHelperStaysBelowABuiltMainType(): Void {
		declined('class R', module(IMPORT, BUILD + MAIN, BUILD + HELPER));
	}

	/** The compiler resolves the import whether or not the helper reads the name. */
	@:killer('M-MTO-EARLY-BUILT-MOVES')
	@:pin('control')
	public function testAnUnreadImportWithholdsTheFixToo(): Void {
		declined('class R', module(IMPORT, BUILD + MAIN, '${BUILD}private class R {}\n'));
	}

	/** Every spelling of an import that brings the static in counts: through the type, by alias, by wildcard, under `#if`. */
	@:killer('M-MTO-EARLY-ALIAS-UNREAD')
	@:pin('control')
	public function testEverySpellingOfTheImportCounts(): Void {
		for (line in [
			'import p.C.C.D;',
			'import p.C.D as E;',
			'import p.C.*;',
			'#if js\nimport p.C.D;\n#end'
		]) declined('class R', module(line, BUILD + MAIN, '${BUILD}private class R {}\n'));
	}

	/** A supertype may hand its build macro down, so a heritage clause counts as one, in a `#if` too. */
	@:killer('M-MTO-EARLY-HERITAGE-UNREAD')
	@:pin('control')
	public function testAHeritageClauseMayBringTheMacro(): Void {
		declined('class R', module(IMPORT, 'class C extends Base {}\n', 'private final class R implements I {}\n'));
		declined('class R', module(IMPORT, 'class C extends Base {}\n', 'private class R #if js implements I #end {}\n'));
	}

	/**
	 * An annotation written in a conditional region leads the declaration behind it, as one written against its keyword does.
	 */
	@:killer('M-MTO-EARLY-GUARDED-TAG-UNREAD')
	@:pin('control')
	public function testAMacroUnderIfCounts(): Void {
		declined(
			'class R',
			module(IMPORT, '#if !macro\n@:build(B.build())\n#end\nclass C {}\n', '#if !macro\n@:build(B.build())\n#end\nclass R {}\n')
		);
		declined('class R', module(IMPORT, BUILD + MAIN, '@:build(B.build())class R {}\n'));
	}

	/**
	 * An enum abstract resolves the imports without a macro of its own, in each of its spellings.
	 */
	@:killer('M-MTO-EARLY-ENUM-ABSTRACT-MOVES')
	@:pin('control')
	public function testAnEnumAbstractStaysBelowABuiltMainType(): Void {
		declined('abstract R', module(IMPORT, BUILD + MAIN, 'enum abstract R(Int) {}\n'));
		declined('abstract R', module(IMPORT, BUILD + MAIN, '@:enum abstract R(Int) {}\n'));
		declined('abstract R', module(IMPORT, BUILD + MAIN, '#if (haxe_ver >= 4.2) enum #else @:enum #end abstract R(Int) {}\n'));
	}

	/** A built enum needs the owner of the static typed, built or not. */
	@:killer('M-MTO-EARLY-BUILT-ENUM-MOVES')
	@:pin('control')
	public function testABuiltEnumStaysBelowAPlainMainType(): Void {
		declined('enum R', module(IMPORT, MAIN, '${BUILD}enum R {\n\tA;\n}\n'));
	}

	/** The owner of the static need not be the main type: a main type moved to the front crosses it the same way. */
	@:killer('M-MTO-EARLY-SECONDARY-OWNER')
	@:pin('control')
	public function testAStaticOfASecondaryTypeCounts(): Void {
		declined('class C', module('import p.C.R.S;', '${BUILD}private class R {}\n', '${BUILD}class C {}\n'), 'class R', MAIN_FIRST);
	}

	/** A helper no macro builds moves, though it reads the imported static. */
	@:killer('M-MTO-EARLY-PLAIN-HELD')
	@:pin('control')
	public function testAPlainHelperStillMoves(): Void {
		moved(IMPORT, BUILD + MAIN, HELPER);
		moved(IMPORT, BUILD + MAIN, 'private class R {\n\n\t#if js\n\tfinal d: String = D;\n\t#end\n\n}\n');
		moved(IMPORT, MAIN, 'enum R {\n\tA;\n}\n');
	}

	@:killer('M-MTO-EARLY-PLAIN-HELD')
	@:pin('control')
	public function testATypedefStillMoves(): Void {
		moved(IMPORT, BUILD + MAIN, 'typedef T = Int;\n');
	}

	/** A plain main type has its fields at once, whatever builds the helper. */
	@:killer('M-MTO-EARLY-PLAIN-OWNER-HELD')
	@:pin('control')
	public function testABuiltHelperMovesAboveAPlainMainType(): Void {
		moved(IMPORT, MAIN, BUILD + HELPER);
	}

	/** An import of the module's own type by its name asks for no field. */
	@:killer('M-MTO-EARLY-TYPE-IMPORT-COUNTS')
	@:pin('control')
	public function testAnImportOfASubTypeStillMoves(): Void {
		moved('import p.C.R;', BUILD + MAIN, '${BUILD}class R {}\n');
		moved('import p.C.C;', BUILD + MAIN, '${BUILD}class R {}\n');
		moved('import p.C;', BUILD + MAIN, '${BUILD}class R {}\n');
	}

	/**
	 * A static imported from another module resolves nothing of this one, nor does a qualified use beside it.
	 */
	@:killer('M-MTO-EARLY-FOREIGN-IMPORT-COUNTS')
	@:pin('control')
	public function testNoSelfImportStillMoves(): Void {
		moved('import p.Other.D;', BUILD + MAIN, BUILD + HELPER);
		moved('import q.C.D;', BUILD + MAIN, '${BUILD}private class R {\n\n\tfinal d: String = C.D;\n\n}\n');
	}

	/** A built helper that stays where it stands, below the main type, holds no other type back. */
	@:killer('M-MTO-EARLY-UNMOVED-HELD')
	@:pin('control')
	public function testABuiltHelperThatStaysBelowHoldsNothing(): Void {
		final src: String = module(IMPORT, BUILD + MAIN, '$BUILD$HELPER\ntypedef T = Int;\n');
		Assert.equals(
			module(IMPORT, 'typedef T = Int;\n', '$BUILD$MAIN\n$BUILD$HELPER'),
			CheckFixture.fixedUnder(new ModuleTypeOrder(), src, AFTER_CLASS)
		);
	}

	/** An enum abstract that owns the static has it no sooner than a built type: nothing that resolves the imports goes above it. */
	@:killer('M-MTO-EARLY-ENUM-ABSTRACT-OWNER')
	@:pin('control')
	public function testAnEnumAbstractOwnerHoldsLikeABuiltOne(): Void {
		for (main in [
			'enum abstract C(Int) {\n\n\tfinal D = 1;\n\n}\n',
			'@:enum abstract C(Int) {\n\n\tfinal D = 1;\n\n}\n'
		]) {
			declined('class R', module(IMPORT, main, '${BUILD}private class R {}\n'), 'abstract C');
			declined('abstract R', module(IMPORT, main, 'enum abstract R(Int) {}\n'), 'abstract C');
			moved(IMPORT, main, 'private class R {}\n');
		}
	}

	/** A module whose import and types share one conditional region is read like one without it. */
	@:killer('M-MTO-EARLY-BUILT-MOVES')
	@:pin('control')
	public function testAModuleWrappedInOneRegionHolds(): Void {
		declined('class R', 'package p;\n\n#if !macro\n$IMPORT\n\n$BUILD$MAIN\n$BUILD$HELPER#end\n');
	}

	private static function module(header: String, first: String, second: String): String {
		return 'package p;\n\n$header\n\n$first\n$second';
	}

	/**
	 * Checks that the one finding over `source` says `type` would move above `owner`, and that no edit was written.
	 */
	private static function declined(type: String, source: String, owner: String = 'class C', options: String = '{}'): Void {
		final run: FixRun = CheckFixture.fixRunUnder(new ModuleTypeOrder(), source, options);
		Assert.equals(1, run.violations.length, source);
		Assert.equals(0, run.edits.length, source);
		final reason: String = run.violations[0].declineReason ?? '';
		Assert.isTrue(reason.indexOf('$type would move above $owner, a static of which the module imports') >= 0, reason);
	}

	/** Checks that the fix puts `helper` above `main`. */
	private static function moved(header: String, main: String, helper: String): Void {
		Assert.equals(module(header, helper, main), CheckFixture.fixedSource(new ModuleTypeOrder(), module(header, main, helper)));
	}

}
