package unit.cli;

import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.grammar.json.JsonQueryPlugin;
import anyparse.grammar.shell.ShellQueryPlugin;
import anyparse.query.cli.DeclarationDelta;

using StringTools;

/**
 * `DeclarationDelta.compare`: a file's change classed as layout, imports, a rename or declarations, and declarations
 * matched by name — an insertion in the middle changes no neighbour, an inserted record leaves every other matched.
 */
@:nullSafety(Strict) class DeclarationDeltaTest extends Test {

	private static final BASE: String = 'package p;\n\nimport a.B;\n\nclass C {\n\tpublic function f(): Int {\n\t\treturn 1;\n\t}\n\n'
		+ '\tpublic function g(): Int {\n\t\treturn 2;\n\t}\n\n\tpublic function h(): Int {\n\t\treturn 3;\n'
		+ '\t}\n}\n';

	private static final BRACE: String = 'package p;\n\nimport a.B;\n\nclass C {\n\tpublic function f(a: Bool): Void {\n\t\tif (a) {\n'
		+ '\t\t\tfoo();\n\t\t}\n\t\tbar();\n\t}\n\n\tpublic function g(): Void {}\n}\n';

	public function testTheSameTextUnderAnotherLayoutIsLayout(): Void {
		final relaid: String = BASE.replace('public function g(): Int {\n\t\treturn 2;\n\t}', 'public function g():Int { return 2; }');
		Assert.equals(ChangeClass.Layout, compareHaxe(BASE, relaid).change);
	}

	public function testAnImportAloneIsImports(): Void {
		final delta: FileDelta = compareHaxe(BASE, BASE.replace('import a.B;\n', 'import a.B;\nimport a.D;\n'));
		Assert.equals(ChangeClass.Imports, delta.change);
		Assert.same(['import a.D;'], delta.headerAdded);
		Assert.same([], delta.headerRemoved);
		Assert.same([], delta.declarations);
	}

	public function testOneConsistentSubstitutionIsARename(): Void {
		final delta: FileDelta = compareHaxe(BASE, BASE.replace('function g()', 'function renamed()'));
		Assert.equals(ChangeClass.Renamed, delta.change);
		Assert.same([{ from: 'g', to: 'renamed' }], delta.renames);
	}

	public function testAnIdentifierKeptAtOnePlaceIsNoRename(): Void {
		Assert.isNull(DeclarationDelta.renamings('a(x); b(x);', 'a(y); b(x);'));
		Assert.isNull(DeclarationDelta.renamings('a(x); b(y);', 'a(z); b(z);'));
		Assert.same([{ from: 'x', to: 'y' }], DeclarationDelta.renamings('a(x); b(x);', 'a(y); b(y);'));
	}

	public function testAWordOfACommentNamesNoRename(): Void {
		final delta: FileDelta = compareHaxe(BASE, BASE.replace('\tpublic function h()', '\t// helper\n\tpublic function h()'));
		final reworded: FileDelta = compareHaxe(
			BASE.replace('\tpublic function h()', '\t// helper\n\tpublic function h()'),
			BASE.replace('\tpublic function h()', '\t// worker\n\tpublic function h()')
		);
		Assert.equals(ChangeClass.Declarations, delta.change);
		Assert.equals(ChangeClass.Declarations, reworded.change);
		Assert.same(['~ FnMember:h +1-1'], summary(reworded));
	}

	/**
	 * A member inserted between two others is the one declaration that changed: matched by name, the members below it
	 * keep their counterparts, where a positional walk reports every one of them as differing.
	 * Killed by arm `M-DECLARATION-DELTA-BY-POSITION`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-BY-POSITION')
	public function testAnInsertedMemberShiftsNoOtherOne(): Void {
		final inserted: String = BASE.replace(
			'\tpublic function g(): Int {', '\tpublic function e(): Int {\n\t\treturn 0;\n\t}\n\n\tpublic function g(): Int {'
		);
		final delta: FileDelta = compareHaxe(BASE, inserted);
		Assert.equals(ChangeClass.Declarations, delta.change);
		Assert.same(['+ FnMember:e 3'], summary(delta));
	}

	public function testAChangedBodyAndARemovedMemberAreTheirOwn(): Void {
		final edited: String = BASE.replace('return 2;', 'return 20;').replace('\n\tpublic function h(): Int {\n\t\treturn 3;\n\t}\n', '');
		final delta: FileDelta = compareHaxe(BASE, edited);
		Assert.same(['~ FnMember:g +1-1', '- FnMember:h 3'], summary(delta));
		Assert.same(['g', 'h'], DeclarationDelta.namesOf(delta));
	}

	public function testADocCommentCountsTowardItsDeclaration(): Void {
		final documented: String = BASE.replace('\tpublic function h()', '\t/** The third. */\n\tpublic function h()');
		Assert.same(['~ FnMember:h +1-0'], summary(compareHaxe(BASE, documented)));
	}

	/**
	 * Records of one list share their name paths, so they are matched by content before order: the record inserted
	 * first is the one addition, and every record after it is matched to itself.
	 * Killed by arm `M-DECLARATION-DELTA-RECORDS-IN-ORDER`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-RECORDS-IN-ORDER')
	public function testAnInsertedRecordLeavesEveryOtherMatched(): Void {
		final base: String = '{\n\t"arms": [\n\t\t{\n\t\t\t"name": "B",\n\t\t\t"note": "b"\n\t\t},\n\t\t{\n\t\t\t"name": "C",\n'
			+ '\t\t\t"note": "c"\n\t\t}\n\t]\n}\n';
		final now: String = base.replace(
			'\t\t{\n\t\t\t"name": "B"', '\t\t{\n\t\t\t"name": "A",\n\t\t\t"note": "a"\n\t\t},\n\t\t{\n\t\t\t"name": "B"'
		);
		final delta: FileDelta = DeclarationDelta.compare(new JsonQueryPlugin(), base, now);
		Assert.equals(ChangeClass.Declarations, delta.change);
		// the list itself gains the record's braces; no record already there changed
		Assert.same(['~', '+', '+'], delta.declarations.map(change -> (change.status: String)));
		Assert.same(['arms', 'arms.name', 'arms.note'], delta.declarations.map(change -> change.key));
	}

	public function testAFileNoGrammarReadsIsCountedInLines(): Void {
		final delta: FileDelta = DeclarationDelta.compareText('a\nb\nc\n', 'a\nB\nc\nd\n');
		Assert.equals(ChangeClass.Text, delta.change);
		Assert.equals(2, delta.added);
		Assert.equals(1, delta.removed);
	}

	/** A closing brace moved past a statement changes the writer's output, so it is never layout. */
	public function testAMovedBraceIsNoLayout(): Void {
		final delta: FileDelta = compareHaxe(BRACE, movedBrace(BRACE));
		Assert.equals(ChangeClass.Declarations, delta.change);
		Assert.same(['~ FnMember:f +1-1'], summary(delta));
	}

	/**
	 * A brace moved beside an added import is no imports-only change: a line of punctuation counts like any other, and
	 * a line's indentation with it.
	 * Killed by arm `M-DECLARATION-DELTA-BODY-TRIMMED`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-BODY-TRIMMED')
	public function testAMovedBraceBesideAnImportIsNoImportsChange(): Void {
		final delta: FileDelta = compareHaxe(BRACE, movedBrace(BRACE.replace('import a.B;\n', 'import a.B;\nimport a.D;\n')));
		Assert.equals(ChangeClass.Declarations, delta.change);
		Assert.same(['import a.D;'], delta.headerAdded);
	}

	/**
	 * A brace moved beside a rename is no rename: the tokens a rename must explain include the punctuation.
	 * Killed by arm `M-DECLARATION-DELTA-BODY-FILTERED`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-BODY-FILTERED')
	public function testAMovedBraceBesideARenameIsNoRename(): Void {
		final delta: FileDelta = compareHaxe(BRACE, movedBrace(BRACE).replace('function g()', 'function h()'));
		Assert.equals(ChangeClass.Declarations, delta.change);
	}

	/**
	 * `pop` renamed to `shift` at its declaration AND at `items.pop()` is no rename: that call names a method of
	 * `Array`, which a rename of the member never reaches.
	 * Killed by arm `M-DECLARATION-DELTA-RENAME-UNBOUND`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-RENAME-UNBOUND')
	public function testAMemberAccessOfTheNameIsNoRename(): Void {
		final base: String =
			'class C {\n\tvar items: Array<Int> = [];\n\n\tpublic function pop(): Int {\n\t\treturn items.pop();\n\t}\n}\n';
		Assert.equals(ChangeClass.Declarations, compareHaxe(base, base.replace('pop', 'shift')).change);
	}

	public function testALocalRenamedAtEveryReferenceIsARename(): Void {
		final base: String = 'class C {\n\tpublic function f(): Int {\n\t\tvar x: Int = 1;\n\t\treturn x + x;\n\t}\n}\n';
		final delta: FileDelta = compareHaxe(base, base.replace('x', 'y'));
		Assert.equals(ChangeClass.Renamed, delta.change);
		Assert.same([{ from: 'x', to: 'y' }], delta.renames);
	}

	/** Two imports swapped are an imports change: of two imports of one simple name the later one binds it. */
	public function testSwappedImportsAreAnImportsChange(): Void {
		final base: String = BASE.replace('import a.B;\n', 'import a.B;\nimport c.B;\n');
		final delta: FileDelta = compareHaxe(base, BASE.replace('import a.B;\n', 'import c.B;\nimport a.B;\n'));
		Assert.equals(ChangeClass.Imports, delta.change);
		Assert.isTrue(delta.headerReordered);
		Assert.same([], delta.headerAdded);
	}

	/** A changed declaration carries the lines it owns in each version, an added one only its new lines, a removed one only its old. */
	public function testADeclarationCarriesItsLinesOfBothVersions(): Void {
		final edited: String = BASE.replace('return 2;', 'return 20;').replace('\n\tpublic function h(): Int {\n\t\treturn 3;\n\t}\n', '');
		final changes: Array<DeclarationChange> = compareHaxe(BASE, edited).declarations;
		Assert.equals('FnMember:g', changes[0].selector);
		Assert.isTrue(changes[0].before.contains('\t\treturn 2;'));
		Assert.isTrue(changes[0].after.contains('\t\treturn 20;'));
		Assert.equals('FnMember:h', changes[1].selector);
		Assert.same([], changes[1].after);
		Assert.isTrue(changes[1].before.contains('\t\treturn 3;'));
	}

	/**
	 * A hunk names the lines an edit deleted ahead of the ones that replaced them, keeps `context` unchanged lines around
	 * each edit and stands one `...` for each run of the rest; a null context keeps them all.
	 */
	public function testAHunkMarksEditsAndElidesTheLinesFarFromThem(): Void {
		final before: Array<String> = ['a', 'b', 'c', 'd', 'e', 'f'];
		final after: Array<String> = ['a', 'b', 'C', 'd', 'e', 'f'];
		Assert.same(
			[DeclarationDelta.ELIDED, '  b', '- c', '+ C', '  d', DeclarationDelta.ELIDED], DeclarationDelta.hunk(before, after, 1)
		);
		Assert.same(['  a', '  b', '- c', '+ C', '  d', '  e', '  f'], DeclarationDelta.hunk(before, after));
		Assert.same(['+ x'], DeclarationDelta.hunk([], ['x'], 2));
		Assert.same(['- x'], DeclarationDelta.hunk(['x'], [], 2));
	}

	/**
	 * A member moved while another one of its type is edited is reported beside that edit: a reorder changes the order
	 * the initializers run in, so no reader of the delta may lose it to the edit.
	 * Killed by arm `M-DECLARATION-DELTA-REORDER-HIDDEN`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-REORDER-HIDDEN')
	public function testAMovedMemberBesideAnEditIsReported(): Void {
		final delta: FileDelta = compareHaxe(fields('x', 'y', 2), fields('y', 'x', 20));
		Assert.equals(ChangeClass.Declarations, delta.change);
		Assert.same(['~ VarMember:x +0-0', '~ FnMember:g +1-1'], summary(delta));
		Assert.same([true, false], delta.declarations.map(change -> change.moved));
		Assert.same(['x', 'g'], DeclarationDelta.namesOf(delta));
	}

	/** A member that is both moved and edited is one row, the edit's counts marked as moved. */
	public function testAMovedAndEditedMemberIsOneRow(): Void {
		final delta: FileDelta = compareHaxe(fields('x', 'y', 2), fields('y', 'x', 2).replace('x: Int = 1', 'x: Int = 10'));
		Assert.same(['~ VarMember:x +1-1'], summary(delta));
		Assert.isTrue(delta.declarations[0].moved);
	}

	/**
	 * A reorder with no other change stays the `(module)` row alone: it already shows the reorder, and naming the members
	 * as well would say it twice.
	 * Killed by arm `M-DECLARATION-DELTA-REORDER-ALONE-DOUBLED`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-REORDER-ALONE-DOUBLED')
	public function testAReorderAloneIsTheModuleRowAlone(): Void {
		final delta: FileDelta = compareHaxe(fields('x', 'y', 2), fields('y', 'x', 2));
		Assert.same([DeclarationDelta.MODULE_REST], delta.declarations.map(change -> change.name));
		Assert.isFalse(delta.declarations[0].moved);
	}

	/** An edit with no reorder marks no member as moved. */
	public function testAnEditAloneMovesNoMember(): Void {
		final delta: FileDelta = compareHaxe(fields('x', 'y', 2), fields('x', 'y', 20));
		Assert.same(['~ FnMember:g +1-1'], summary(delta));
		Assert.isFalse(delta.declarations[0].moved);
	}

	/**
	 * A blank line between two fields, or below a one-line typedef, is kept by the writer as the source has it; adding or
	 * removing one is layout all the same.
	 * Killed by arm `M-DECLARATION-LINES-BLANK-COUNTED`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-LINES-BLANK-COUNTED')
	public function testABlankLineAddedOrRemovedIsLayout(): Void {
		final typedefs: String = 'typedef A = { x: Int }\n\ntypedef B = { y: Int }\n';
		final tight: String = fields('x', 'y', 2);
		for (pair in [
			{ spaced: typedefs, dense: typedefs.replace('\n\n', '\n') },
			{ spaced: tight.replace('\tvar y', '\n\tvar y'), dense: tight }
		]) {
			final removed: FileDelta = compareHaxe(pair.spaced, pair.dense);
			final added: FileDelta = compareHaxe(pair.dense, pair.spaced);
			Assert.equals(ChangeClass.Layout, removed.change);
			Assert.equals(ChangeClass.Layout, added.change);
			Assert.same([], removed.declarations);
			Assert.same([], added.declarations);
		}
	}

	/**
	 * A blank line beside an edit, an added import or a rename neither names its declaration nor changes the class.
	 * Killed by arm `M-DECLARATION-LINES-BLANK-COUNTED`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-LINES-BLANK-COUNTED')
	public function testABlankLineBesideAnotherChangeIsNotNamed(): Void {
		final tight: String = fields('x', 'y', 2);
		final spaced: String = tight.replace('\tvar y', '\n\tvar y');
		Assert.same(['~ FnMember:g +1-1'], summary(compareHaxe(tight, spaced.replace('return 2', 'return 20'))));
		Assert.same(['~ FnMember:g +1-1'], summary(compareHaxe(spaced, tight.replace('return 2', 'return 20'))));
		Assert.equals(ChangeClass.Imports, compareHaxe(tight, spaced.replace('package p;\n', 'package p;\n\nimport a.D;\n')).change);
		Assert.equals(ChangeClass.Renamed, compareHaxe(tight, spaced.replace('function g()', 'function h()')).change);
	}

	/**
	 * A blank line inside a comment or a string is text of the file, never layout, in both directions.
	 * Killed by arm `M-DECLARATION-LINES-REGION-BLANK-DROPPED`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-LINES-REGION-BLANK-DROPPED')
	public function testABlankLineInsideACommentOrAStringIsNoLayout(): Void {
		for (spaced in [
			'class C {\n\t/*\n\t\ta\n\n\t\tb\n\t*/\n\tvar s: Int = 1;\n}\n',
			'class C {\n\tvar s: String = "a\n\nb";\n}\n',
			"class C {\n\tvar s: String = '${1}a\n\nb';\n}\n"
		]) {
			final dense: String = spaced.replace('a\n\n', 'a\n');
			Assert.equals(ChangeClass.Declarations, compareHaxe(spaced, dense).change);
			Assert.equals(ChangeClass.Declarations, compareHaxe(dense, spaced).change);
		}
	}

	/**
	 * A blank line of a heredoc body is data the script writes, though the shell grammar reports no lexical region for it.
	 * Killed by arm `M-DECLARATION-LINES-LEAF-BLANK-DROPPED`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-LINES-LEAF-BLANK-DROPPED')
	public function testABlankLineOfAHeredocBodyIsNoLayout(): Void {
		final spaced: String = 'cat <<EOF\na\n\nb\nEOF\n';
		final dense: String = spaced.replace('a\n\n', 'a\n');
		final plugin: ShellQueryPlugin = new ShellQueryPlugin();
		Assert.equals(ChangeClass.Declarations, DeclarationDelta.compare(plugin, spaced, dense).change);
		Assert.equals(ChangeClass.Declarations, DeclarationDelta.compare(plugin, dense, spaced).change);
	}

	/**
	 * The shell command that owns the file's last, empty line keeps its counterpart when a command is inserted above it.
	 * Killed by arm `M-DECLARATION-DELTA-OWNED-LINES-UNPAIRED`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-OWNED-LINES-UNPAIRED')
	public function testAnInsertedShellCommandMovesNoOtherOne(): Void {
		final delta: FileDelta = DeclarationDelta.compare(new ShellQueryPlugin(), 'a\nb\n', 'a\nz\nb\n');
		Assert.equals(ChangeClass.Declarations, delta.change);
		Assert.same([], [ for (change in delta.declarations) if (change.moved && change.name == 'b') change.selector ]);
	}

	/**
	 * A conditional's member that only gained a blank line above it keeps its counterpart when a branch goes in before its own.
	 * Killed by arm `M-DECLARATION-DELTA-CONTENT-UNPAIRED`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-CONTENT-UNPAIRED')
	public function testABlankLineBesideAnInsertedBranchMovesNoMember(): Void {
		final before: String = 'class C {\n\t#if a\n\tvar q: Int;\n\t#elseif b\n\tvar p: Int;\n\tvar q: Float;\n\t#end\n}\n';
		final after: String =
			'class C {\n\t#if z\n\tvar q: String;\n\t#elseif a\n\tvar q: Int;\n\t#elseif b\n\tvar p: Int;\n\n\tvar q: Float;\n\t#end\n}\n';
		Assert.same(['q', 'q'], compareHaxe(before, after).declarations.map(change -> change.name));
	}

	/**
	 * A blank line above an import that a declaration took over is no line the header lost.
	 * Killed by arm `M-DECLARATION-DELTA-HEADER-BLANKS-KEPT`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-HEADER-BLANKS-KEPT')
	public function testABlankLineLeavingTheHeaderIsNoHeaderRow(): Void {
		final before: String = 'package p;\n\nimport a.B;\nclass C {}\n';
		final after: String = 'package p;\n\nvar zz: Int;\nimport a.B;\nclass C {}\n';
		Assert.same([], compareHaxe(before, after).headerRemoved);
	}

	/**
	 * A file added whole names its declarations alone: its last, empty line is no change of the module around them.
	 * Killed by arm `M-DECLARATION-DELTA-REST-BLANKS-KEPT`.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-DELTA-REST-BLANKS-KEPT')
	public function testAnAddedFileHasNoModuleRow(): Void {
		final delta: FileDelta = compareHaxe('', 'class C {\n\tvar a: Int;\n}\n');
		Assert.same([], [ for (change in delta.declarations) if (change.selector == DeclarationDelta.MODULE_REST) change.selector ]);
		Assert.isTrue(delta.declarations.length > 0);
	}

	private static function compareHaxe(base: String, now: String): FileDelta {
		return DeclarationDelta.compare(new HaxeQueryPlugin(), base, now);
	}

	/** `source` with the `if`'s closing brace moved past the call after it. */
	private static function movedBrace(source: String): String {
		return source.replace('\t\t\tfoo();\n\t\t}\n\t\tbar();\n', '\t\t\tfoo();\n\t\t\tbar();\n\t\t}\n');
	}

	/** `<status> <selector> <lines>`: `+added-removed` for a changed declaration, the lines spanned for any other. */
	private static function summary(delta: FileDelta): Array<String> {
		return delta.declarations.map(change -> '${change.status} ${change.selector} ${linesOf(change)}');
	}

	private static function linesOf(change: DeclarationChange): String {
		return change.status == Changed ? '+${change.added}-${change.removed}' : '${change.spanLines}';
	}

	/**
	 * A class holding the fields named by `first` then `second` ('x' or
	 * 'y'), and `g` returning `result`; no blank line between the fields.
	 */
	private static function fields(first: String, second: String, result: Int): String {
		inline function field(name: String): String {
			return '\tvar $name: Int = ${name == 'x' ? 1 : 2};\n';
		}
		return 'package p;\n\nclass C {\n${field(first)}${field(second)}\n\tpublic function g(): Int {\n\t\treturn $result;\n\t}\n}\n';
	}

}
