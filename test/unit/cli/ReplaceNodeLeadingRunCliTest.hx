package unit.cli;

#if (sys || nodejs)
import sys.FileSystem;
import sys.io.File;
#end
import anyparse.query.Cli;

using StringTools;

/**
 * What `apq replace-node` does with the metas and modifiers in front of the replaced declaration's keyword: a half the
 * new source spells nothing of stays, a half it spells is taken as written, and the `wrote` line names what was kept
 * and what went — or says nothing when nothing differs.
 */
class ReplaceNodeLeadingRunCliTest extends Test {

	private static inline final MEMBER: String = 'class C {\n\t/** Doc. */\n\t@:keep\n\tpublic static function f():Int\n\t\treturn 1;\n}\n';
	private static inline final TYPE: String = '/** Doc. */\n@:keep\nprivate final class C {}\n';
	private static inline final BEHIND: String = 'class C {\n\t@:keep\n\t/** Doc. */\n\tpublic function f() {}\n}\n';

	@:killer('M-REPLACE-PREFIX-TAKES-NOTHING')
	@:killer('M-REPLACE-NODE-NOTE-UNPRINTED')
	@:pin('control')
	public function testAMemberSpelledBareKeepsItsWholeRun(): Void {
		expect(MEMBER, 'FnMember:f', 'function f():Int return 2;', MEMBER.replace('return 1', 'return 2'), 'kept @:keep public static');
	}

	@:killer('M-PREFIX-ANNOTATION-HALF-LOST')
	@:pin('control')
	public function testAMemberSpelledWithModifiersKeepsItsMetas(): Void {
		expect(MEMBER, 'FnMember:f', 'public static function f():Int return 2;', MEMBER.replace('return 1', 'return 2'), 'kept @:keep');
	}

	@:killer('M-PREFIX-MODIFIER-HALF-LOST')
	@:pin('control')
	public function testAMemberSpelledWithAMetaKeepsItsModifiers(): Void {
		expect(
			MEMBER, 'FnMember:f', '@:pure function f():Int return 1;', MEMBER.replace('@:keep', '@:pure'),
			'kept public static, dropped @:keep'
		);
	}

	@:killer('M-REPLACE-PREFIX-LOSS-UNNAMED')
	@:pin('control')
	public function testAMemberSpelledWithSomeModifiersIsTakenAsWritten(): Void {
		expect(MEMBER, 'FnMember:f', '@:keep static function f():Int return 1;', MEMBER.replace('public ', ''), 'dropped public');
	}

	@:killer('M-REPLACE-PREFIX-RESPELLED-NAMED')
	@:pin('control')
	public function testAMemberSpelledInFullSaysNothing(): Void {
		expect(MEMBER, 'FnMember:f', '@:keep public static function f():Int return 2;', MEMBER.replace('return 1', 'return 2'), null);
	}

	@:killer('M-REPLACE-PREFIX-AHEAD-OF-DOC')
	@:pin('control')
	public function testANewDocReplacesTheOldOneAheadOfTheKeptRun(): Void {
		expect(
			MEMBER, 'FnMember:f', '/** New. */\nfunction f():Int return 1;', MEMBER.replace('Doc.', 'New.'), 'kept @:keep public static'
		);
	}

	@:killer('M-PREFIX-FOLDED-CLASS-MODIFIER-UNREAD')
	@:pin('control')
	public function testATypeSpelledBareKeepsItsWholeRun(): Void {
		expect(TYPE, 'ClassDecl:C', 'class C {\n\tvar x:Int;\n}', TYPE.replace('{}', '{\n\tvar x:Int;\n}'), 'kept @:keep private final');
	}

	@:killer('M-PREFIX-WRITTEN-FOLD-UNCOUNTED')
	@:pin('control')
	public function testATypeSpelledFinalKeepsItsMetas(): Void {
		expect(TYPE, 'ClassDecl:C', 'final class C {}', TYPE.replace('private ', ''), 'kept @:keep, dropped private');
	}

	@:killer('M-PREFIX-MODIFIER-HALF-LOST')
	@:pin('control')
	public function testATypeSpelledWithAMetaKeepsItsModifiers(): Void {
		expect(TYPE, 'ClassDecl:C', '@:pure class C {}', TYPE.replace('@:keep', '@:pure'), 'kept private final, dropped @:keep');
	}

	@:killer('M-REPLACE-PREFIX-RESPELLED-NAMED')
	@:pin('control')
	public function testATypeSpelledInFullSaysNothing(): Void {
		expect(TYPE, 'ClassDecl:C', '@:keep private final class D {}', TYPE.replace('C', 'D'), null);
	}

	@:killer('M-PREFIX-NESTED-MODIFIERS-UNREAD')
	@:pin('control')
	public function testAFinalMethodKeepsTheModifiersWrittenAfterFinal(): Void {
		final source: String = 'class C {\n\tfinal static public function f():Int\n\t\treturn 1;\n}\n';
		expect(source, 'FnMember:f', 'function f():Int return 2;', source.replace('return 1', 'return 2'), 'kept final static public');
	}

	@:killer('M-PREFIX-FOLD-CROSSES-KINDS')
	@:pin('control')
	public function testFinalStaysBehindWhenTheDeclarationBecomesAnotherKind(): Void {
		expect(TYPE, 'ClassDecl:C', 'interface C {}', TYPE.replace('final class', 'interface'), 'kept @:keep private, dropped final');
	}

	@:killer('M-PREFIX-KIND-REGION-CROSSES-KINDS')
	@:pin('control')
	public function testARegionThatMakesTheKindStaysOnlyAheadOfThatKind(): Void {
		final region: String = '#if (haxe_ver >= 4.2) enum #else @:enum #end';
		final source: String = '$region\nabstract E(Int) {}\n';
		expect(source, 'AbstractDecl:E', 'abstract E(Float) {}', source.replace('Int', 'Float'), 'kept #if (haxe_ver >= 4.2) enum @:enum');
		expect(source, 'AbstractDecl:E', 'class E {}', 'class E {}\n', 'dropped #if (haxe_ver >= 4.2) enum @:enum');
		expect(
			source, 'AbstractDecl:E', 'enum abstract E(Int) {}', 'enum abstract E(Int) {}\n', 'dropped #if (haxe_ver >= 4.2) enum @:enum'
		);
	}

	@:killer('M-PREFIX-CUT-THROUGH-INTERLEAVED')
	@:pin('control')
	public function testAnAnnotationAmongTheModifiersIsNotCutOutOfThem(): Void {
		final source: String = 'class C {\n\tpublic #if js @:keep #end static function f() {}\n}\n';
		expect(source, 'FnMember:f', 'static function f() {}', 'class C {\n\tstatic function f() {}\n}\n', 'dropped #if js @:keep public');
		expect(
			source, 'FnMember:f', '@:pure function f() {}', 'class C {\n\t@:pure\n\tfunction f() {}\n}\n',
			'dropped #if js @:keep public static'
		);
	}

	@:killer('M-REPLACE-PREFIX-TO-FIRST-OF-SEVERAL')
	@:pin('control')
	public function testSeveralDeclarationsTakeOverNothing(): Void {
		expect(
			MEMBER, 'FnMember:f', 'function a() {}\n\npublic function b() {}',
			'class C {\n\t/** Doc. */\n\tfunction a() {}\n\n\tpublic function b() {}\n}\n', 'dropped @:keep static'
		);
	}

	@:killer('M-PREFIX-REGION-READ-AS-DECLARATION')
	@:pin('control')
	public function testADeclarationInsideARegionTakesTheRunInThere(): Void {
		expect(
			'class C {\n\tstatic function f() {}\n}\n', 'FnMember:f', '#if js\nfunction f() {}\n#end',
			'class C {\n\t#if js\n\tstatic function f() {}\n\t#end\n}\n', 'kept static'
		);
	}

	@:killer('M-REPLACE-PREFIX-KEPT-ON-OPERAND')
	@:pin('control')
	public function testAnAnnotatedOperandLosesItsAnnotationByName(): Void {
		expect(
			'class C {\n\tfunction f() {\n\t\t@:privateAccess a.b;\n\t}\n}\n', 'FieldAccess:b', 'c + d',
			'class C {\n\tfunction f() {\n\t\tc + d;\n\t}\n}\n', 'dropped @:privateAccess'
		);
	}

	@:killer('M-REPLACE-PREFIX-OF-ADDRESSED-ANNOTATION')
	@:pin('control')
	public function testAnAnnotationAddressedAloneLeavesTheRestUnmentioned(): Void {
		expect(MEMBER, 'Meta', '@:pure', MEMBER.replace('@:keep', '@:pure'), null);
	}

	@:killer('M-REPLACE-PREFIX-ON-DELETION')
	@:pin('control')
	public function testADeletionMentionsNoRun(): Void {
		expect('class C { @:keep public function f() {} }\n', 'FnMember:f', '', 'class C {}\n', null);
		expect('class C {\n\tpublic static function f() {}\n\n\tvar a:Int;\n}\n', 'FnMember:f', '', 'class C {\n\tvar a:Int;\n}\n', null);
	}

	@:killer('M-REPLACE-PREFIX-RESPELLED-NAMED')
	@:pin('control')
	public function testARespelledArgumentIsNoLoss(): Void {
		final source: String = 'class C {\n\t@:access(a.B)\n\tfunction f() {}\n}\n';
		expect(source, 'FnMember:f', '@:access(c.D) function f() {}', source.replace('a.B', 'c.D'), null);
	}

	@:killer('M-PREFIX-READS-PAST-NEIGHBOUR')
	@:pin('control')
	public function testOnlyTheReplacedMembersOwnRunIsRead(): Void {
		expect(
			'class C {\n\t@:keep\n\tpublic var a:Int;\n\n\tstatic function f() {}\n\n\tpublic var b:Int;\n}\n', 'FnMember:f',
			'function g() {}', 'class C {\n\t@:keep\n\tpublic var a:Int;\n\n\tstatic function g() {}\n\n\tpublic var b:Int;\n}\n',
			'kept static'
		);
	}

	@:killer('M-PREFIX-WINDOW-END-INCLUSIVE')
	@:pin('control')
	public function testAMemberTouchingTheNewSourceIsNotPartOfIt(): Void {
		expect(
			'class C {\n\tstatic function f() {}var b:Int;\n}\n', 'FnMember:f', 'function g() {}',
			'class C {\n\tstatic function g() {}\n\n\tvar b:Int;\n}\n', 'kept static'
		);
	}

	@:killer('M-PREFIX-REGION-UNREAD-BESIDE-ANOTHER')
	@:pin('control')
	public function testADeclarationBehindARegionCountsBesideTheOneInside(): Void {
		expect(
			'class C {\n\tstatic function f() {}\n}\n', 'FnMember:f', '#if js\nfunction a() {}\n#end\nfunction b() {}',
			'class C {\n\t#if js\n\tfunction a() {}\n\t#end\n\n\tfunction b() {}\n}\n', 'dropped static'
		);
	}

	@:killer('M-PREFIX-DECLARATION-KEYWORD-FOLDED')
	@:pin('control')
	public function testAFinalFieldsKeywordIsNoModifier(): Void {
		expect(
			'class C {\n\tpublic final a:Int = 1;\n}\n', 'FinalMember:a', 'var a:Int = 1;', 'class C {\n\tpublic var a:Int = 1;\n}\n',
			'kept public'
		);
	}

	@:killer('M-REPLACE-PREFIX-OF-TOUCHING-ANNOTATION')
	@:pin('control')
	public function testAnAnnotationTouchingItsDeclarationIsStillReplacedAlone(): Void {
		expect(
			'class C {\n\t@:access(a.B)function f() {}\n}\n', 'MetaCall', '@:access(c.D)',
			'class C {\n\t@:access(c.D)\n\tfunction f() {}\n}\n', null
		);
	}

	@:killer('M-REPLACE-NODE-HELP-OMITS-NOTE')
	@:pin('control')
	public function testTheHelpStatesWhatStaysAndWhatIsNamed(): Void {
		#if (sys || nodejs)
		final help: String = CliFixture.captureStdout(() -> Cli.run(['replace-node', '--help']));
		Assert.isTrue(help.contains('metas, or the modifiers, in front of a declaration stay when the new'), help);
		Assert.isTrue(help.contains('source spells none of them; spelled, they are taken as written'), help);
		Assert.isTrue(help.contains('names what was kept and what went'), help);
		#else
		Assert.pass('non-sys target');
		#end
	}

	@:killer('M-PREFIX-FOLDED-KEYWORD-AS-OWN')
	@:pin('control')
	public function testAFinalMethodSpelledBareStaysFinal(): Void {
		final source: String = 'class C {\n\t@:keep\n\tpublic static final function f() {}\n}\n';
		expect(source, 'FnMember:f', 'function g() {}', source.replace('f()', 'g()'), 'kept @:keep public static final');
	}

	@:killer('M-REPLACE-PREFIX-DOC-BEHIND-META-DOUBLED')
	@:pin('control')
	public function testANewDocReplacesTheOneBehindAMeta(): Void {
		expect(
			BEHIND, 'FnMember:f', '/** New. */function f() { x(); }',
			'class C {\n\t/** New. */\n\t@:keep\n\tpublic function f() {\n\t\tx();\n\t}\n}\n', 'kept @:keep public'
		);
		expect(
			'@:keep\n/** Doc. */\nprivate class C {}\n', 'ClassDecl:C', '/** New. */ class C {}',
			'/** New. */\n@:keep\nprivate class C {}\n', 'kept @:keep private'
		);
	}

	@:killer('M-REPLACE-PREFIX-WITH-DOC-UNHEARD')
	@:pin('control')
	public function testWithDocTakesTheDocBehindAMetaToo(): Void {
		expect(
			BEHIND, 'FnMember:f', 'function f() {}', 'class C {\n\t@:keep\n\tpublic function f() {}\n}\n',
			'kept @:keep public, dropped 1 doc comment', true
		);
		expect(
			'/** Doc. */\n@:keep\n/** Doc behind. */\nclass C {}\n', 'ClassDecl:C', 'class C {}', '@:keep\nclass C {}\n',
			'kept @:keep, dropped 2 doc comments', true
		);
	}

	@:killer('M-REPLACE-PREFIX-DOC-IN-BODY-AS-OWN')
	@:pin('control')
	public function testADocInsideTheNewBodyIsNotTheDeclarationsOwn(): Void {
		expect(
			BEHIND, 'FnMember:f', 'function f() {\n\t/** Inner. */\n\tx();\n}',
			'class C {\n\t@:keep\n\n\t/** Doc. */\n\tpublic function f() {\n\t\t/** Inner. */\n\t\tx();\n\t}\n}\n', 'kept @:keep public'
		);
	}

	@:killer('M-REPLACE-PREFIX-LOST-DOC-UNNAMED')
	@:pin('control')
	public function testADocLostWithItsHalfIsNamed(): Void {
		expect(
			'class C {\n\t/** Doc. */\n\tvar a:Int;\n\n\t@:keep\n\t/** Doc. */public function f() {}\n\n\t/** Doc. */\n\tvar b:Int;\n}\n',
			'FnMember:f', '@:pure public function f() {}',
			'class C {\n\t/** Doc. */\n\tvar a:Int;\n\n\t@:pure\n\tpublic function f() {}\n\n\t/** Doc. */\n\tvar b:Int;\n}\n',
			'dropped @:keep and 1 doc comment'
		);
		expect(
			'class C {\n\t@:keep public /** Doc. */function f() {}\n}\n', 'FnMember:f', '@:keep public function f() {}',
			'class C {\n\t@:keep\n\tpublic function f() {}\n}\n', 'dropped 1 doc comment'
		);
	}

	@:killer('M-REPLACE-PREFIX-LOST-NOTE-UNNAMED')
	@:pin('control')
	public function testANoteLostWithItsHalfIsNamed(): Void {
		expect(
			'class C {\n\t@:keep // why\n\t// more\n\tpublic function f() {}\n}\n', 'FnMember:f', '@:pure function f() {}',
			'class C {\n\t@:pure\n\tpublic function f() {}\n}\n', 'kept public, dropped @:keep and 2 comments'
		);
	}

	@:killer('M-REPLACE-PREFIX-CARRIED-NOTE-NAMED')
	@:pin('control')
	public function testANoteGoesWithTheHalfItStandsIn(): Void {
		final source: String = 'class C {\n\t@:keep // why\n\tpublic /* open */ static function f() {\n\t\t// body\n\t}\n}\n';
		expect(
			source, 'FnMember:f', 'private function f() {}', 'class C {\n\t@:keep // why\n\tprivate function f() {}\n}\n',
			'kept @:keep, dropped public static and 1 comment'
		);
		expect(
			source, 'FnMember:f', '@:pure function f() {}', 'class C {\n\t@:pure\n\tpublic /* open */ static function f() {}\n}\n',
			'kept public static, dropped @:keep and 1 comment'
		);
	}

	@:killer('M-REPLACE-PREFIX-RESPELLED-NOTE-NAMED')
	@:pin('control')
	public function testANoteSpelledAgainIsNoLoss(): Void {
		final doc: String = '/**\n\t * One\n\t * two.\n\t */';
		final source: String = 'class C {\n\t@:keep\n\n\t$doc\n\tpublic function f() {}\n}\n';
		expect(source, 'FnMember:f', '@:keep\n${doc.replace('\t', '')}\npublic function f() {}', source, null);
		expect(
			'class C {\n\t@:keep // why\n\tpublic function f() {}\n}\n', 'FnMember:f', '@:keep public function f() {} // why',
			'class C {\n\t@:keep\n\tpublic function f() {} // why\n}\n', null
		);
	}

	@:killer('M-REPLACE-PREFIX-BANNER-AS-OLD-DOC')
	@:pin('control')
	public function testABannerTheNewDocReplacesIsNamed(): Void {
		expect('/* Banner. */\nclass C {}\n', 'ClassDecl:C', '/** New. */\nclass C {}', '/** New. */\nclass C {}\n', 'dropped 1 comment');
	}

	@:killer('M-PREFIX-FOLDED-MODIFIER-UNREAD')
	@:pin('control')
	public function testAnAbstractClassSpelledBareStaysAbstract(): Void {
		final source: String = '@:keep\nprivate abstract class C {}\n';
		expect(source, 'AbstractClassDecl:C', 'class D {}', source.replace('C', 'D'), 'kept @:keep private abstract');
		expect(source, 'AbstractClassDecl:C', 'final class C {}', '@:keep\nfinal class C {}\n', 'kept @:keep, dropped private abstract');
		expect(
			source, 'AbstractClassDecl:C', 'interface C {}', '@:keep\nprivate interface C {}\n', 'kept @:keep private, dropped abstract'
		);
	}

	@:killer('M-PREFIX-FOLDED-MODIFIER-UNREAD')
	@:pin('control')
	public function testAnEnumAbstractSpelledBareStaysEnum(): Void {
		final source: String = 'private enum abstract E(Int) {}\n';
		expect(source, 'EnumAbstractDecl:E', 'abstract E(Float) {}', source.replace('Int', 'Float'), 'kept private enum');
	}

	@:killer('M-REPLACE-PREFIX-OWN-KEYWORD-LOST')
	@:pin('control')
	public function testAModifierTheNewKindIsNamedByIsNoLoss(): Void {
		expect('private enum abstract E(Int) {}\n', 'EnumAbstractDecl:E', 'enum E {}', 'private enum E {}\n', 'kept private');
	}

	@:killer('M-PREFIX-FOLDED-MODIFIER-UNREAD')
	@:pin('control')
	public function testALocalDeclarationSpelledBareKeepsItsModifier(): Void {
		final source: String =
			'class C {\n\tfunction f() {\n\t\tinline function g() {}\n\t\tstatic var a = 1;\n\t\tstatic final b = 1;\n\t}\n}\n';
		expect(source, 'LocalInlineFnStmt:g', 'function h() {}', source.replace('g()', 'h()'), 'kept inline');
		expect(source, 'StaticVarStmt:a', 'var a = 2;', source.replace('a = 1', 'a = 2'), 'kept static');
		expect(source, 'StaticFinalStmt:b', 'final b = 2;', source.replace('b = 1', 'b = 2'), 'kept static');
	}

	@:killer('M-REPLACE-PREFIX-CARRIED-NOTE-NAMED')
	@:pin('control')
	public function testADocWrittenAgainstTheKeywordStaysWithItsHalf(): Void {
		expect(
			'class C {\n\t@:keep public /** Doc. */function f() {}\n}\n', 'FnMember:f', 'function g() {}',
			'class C {\n\t@:keep\n\tpublic /** Doc. */ function g() {}\n}\n', 'kept @:keep public'
		);
	}

	@:killer('M-REPLACE-PREFIX-NOTE-AS-OWN-DOC')
	@:pin('control')
	public function testALineCommentOfTheNewSourceIsNoDoc(): Void {
		expect(
			BEHIND, 'FnMember:f', '// note\nfunction f() {}',
			'class C {\n\t// note\n\t@:keep\n\n\t/** Doc. */\n\tpublic function f() {}\n}\n', 'kept @:keep public'
		);
	}

	@:killer('M-SET-MODIFIER-HELP-FINAL-UNSENT')
	@:pin('control')
	public function testTheSetModifierHelpSendsAFinalToPatch(): Void {
		#if (sys || nodejs)
		final help: String = CliFixture.captureStdout(() -> Cli.run(['set-modifier', '--help']));
		Assert.isTrue(help.contains('`final` is not handled (it is part of the declaration; use patch).'), help);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Replace `select` in `source` by `newSource` through the CLI, with `--with-doc` when `withDoc`: the file must read
	 * `expected`, the answer end in `detail`.
	 */
	private function expect(
		source: String, select: String, newSource: String, expected: String, detail: Null<String>, withDoc: Bool = false
	): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('replace_run', source);
		final args: Array<String> = ['replace-node', file, '--select', select, newSource, '--write', '--reformat'];
		if (withDoc) args.push('--with-doc');
		var code: Int = -1;
		final answer: String = CliFixture.captureStderr(() -> code = Cli.run(args));
		final written: String = File.getContent(file);
		FileSystem.deleteFile(file);
		Assert.equals(0, code, answer);
		Assert.equals(expected, written);
		final tail: String = detail == null ? '' : ' ($detail)';
		Assert.equals('apq replace-node: wrote $file$tail\n', answer);
		#else
		Assert.pass('non-sys target');
		#end
	}

}
