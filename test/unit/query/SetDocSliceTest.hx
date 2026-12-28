package unit.query;

import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.SetDoc;

using StringTools;

/**
 * Probe for `apq set-doc` — add or replace a declaration's doc-comment without
 * touching the declaration. Drives `SetDoc.setDoc` directly on in-memory
 * sources (pure, JS-native) with `reformat = true` so the in-memory fixtures
 * need not be writer-canonical: a doc is inserted before an undocumented
 * member, an existing leading doc is replaced, and a cursor off any node is an
 * `Err`.
 */
class SetDocSliceTest extends Test {

	/** A doc-comment is inserted before an undocumented member; the member survives. */
	public function testAddsDocToUndocumented(): Void {
		final src: String = 'package p;\nclass C {\n\tpublic function f(): Int return 1;\n}';
		final text: String = okText(SetDoc.setDoc(src, 3, 2, 'Returns one.', true, new HaxeQueryPlugin()));
		Assert.isTrue(text.contains('/**'));
		Assert.isTrue(text.contains('Returns one.'));
		Assert.isTrue(text.contains('function f'));
	}

	/**
	 * The op owns the gutter, so a caller who writes one too gets ` * \t * text` — a corruption
	 * the writer re-emits verbatim, `fmt --list` calls canonical and no lint rule reads. The
	 * supplied gutter is stripped instead. The assertion names the whole block in one string so
	 * an untransformed payload cannot satisfy it.
	 */
	public function testCallerSuppliedGutterIsStripped(): Void {
		final src: String = 'package p;\nclass C {\n\tpublic function f(): Int return 1;\n}';
		final text: String = okText(SetDoc.setDoc(src, 3, 2, 'One.\n\t * Two.\n * Three.', true, new HaxeQueryPlugin()));
		Assert.isTrue(text.contains('/**\n\t * One.\n\t * Two.\n\t * Three.\n\t */'), text);
	}

	/**
	 * A FLUSH `* item` is a markdown bullet, not a gutter, and survives — the strip requires
	 * leading whitespace before the star, which is what keeps the two apart. Green at base by
	 * construction (nothing stripped anything then); its value is the mutation that leaves it
	 * standing. Returning `RefactorSupport.ungutter` to the identity flips
	 * `testCallerSuppliedGutterIsStripped` here and `testCallerSuppliedGutterIsNotDoubled` in
	 * `CommentRewriteSliceTest`, and those two ONLY; this test does not move, which is
	 * what says the strip reads the whitespace and not the star.
	 */
	public function testFlushBulletSurvives(): Void {
		final src: String = 'package p;\nclass C {\n\tpublic function f(): Int return 1;\n}';
		final text: String = okText(SetDoc.setDoc(src, 3, 2, 'Items:\n* first\n* second', true, new HaxeQueryPlugin()));
		Assert.isTrue(text.contains('/**\n\t * Items:\n\t * * first\n\t * * second\n\t */'), text);
	}

	/** An existing leading doc is replaced, not duplicated. */
	public function testReplacesExistingDoc(): Void {
		final src: String = 'package p;\nclass C {\n\t/** old doc */\n\tpublic function f(): Int return 1;\n}';
		final text: String = okText(SetDoc.setDoc(src, 4, 2, 'new doc', true, new HaxeQueryPlugin()));
		Assert.isTrue(text.contains('new doc'));
		Assert.isFalse(text.contains('old doc'));
	}

	/** A multi-line doc text becomes one ` * ` line per line. */
	public function testMultiLineDoc(): Void {
		final src: String = 'package p;\nclass C {\n\tpublic function f(): Int return 1;\n}';
		final text: String = okText(SetDoc.setDoc(src, 3, 2, 'First line.\nSecond line.', true, new HaxeQueryPlugin()));
		Assert.isTrue(text.contains('First line.'));
		Assert.isTrue(text.contains('Second line.'));
	}

	/** A cursor on no node is an error. */
	public function testBadPositionIsError(): Void {
		final src: String = 'package p;\nclass C {}';
		Assert.isTrue(isErr(SetDoc.setDoc(src, 99, 2, 'x', true, new HaxeQueryPlugin())));
	}

	/**
	 * Of two stacked leading doc blocks only the nearest is the declaration's: the one above
	 * it usually documents a declaration that moved away, and its text exists nowhere else.
	 */
	@:pin('control')
	@:killer('M-SET-DOC-EVERY-BLOCK')
	public function testKeepsAFurtherDocBlock(): Void {
		final src: String = 'package p;\nclass C {\n\t/** first */\n\t/** second */\n\tpublic function f(): Int return 1;\n}';
		final text: String = okText(SetDoc.setDoc(src, 5, 2, 'fresh', true, new HaxeQueryPlugin()));
		Assert.isTrue(text.contains('fresh'));
		Assert.isTrue(text.contains('/** first */'));
		Assert.isFalse(text.contains('second'));
	}

	/**
	 * A DISTINCT block comment above the doc (a license / section banner) is NOT
	 * swallowed — only the immediately-preceding doc is replaced.
	 */
	public function testPreservesBlockCommentAboveDoc(): Void {
		final src: String = 'package p;\nclass C {\n\t/* license */\n\t/** old doc */\n\tpublic function f(): Int return 1;\n}';
		final text: String = okText(SetDoc.setDoc(src, 5, 2, 'fresh', true, new HaxeQueryPlugin()));
		Assert.isTrue(text.contains('license'));
		Assert.isTrue(text.contains('fresh'));
		Assert.isFalse(text.contains('old doc'));
	}

	/** The doc of an undocumented declaration's neighbour is out of reach: the neighbour's own code stands between. */
	@:pin('control')
	@:killer('M-SET-DOC-NEIGHBOUR-DOC-TAKEN')
	public function testKeepsTheDocOfTheDeclarationAbove(): Void {
		final above: String = '/** about A */\nclass A {}\n\n';
		Assert.equals(
			'$above/**\n * fresh\n */\nclass G {}\n',
			okText(SetDoc.setDoc('${above}class G {}\n', 4, 1, 'fresh', true, new HaxeQueryPlugin()))
		);
	}

	/** A doc block glued to its declaration is its doc like any other. */
	@:pin('control')
	@:killer('M-SET-DOC-GLUED-DOC-MISSED')
	public function testReplacesADocGluedToItsDeclaration(): Void {
		Assert.equals(
			'/**\n * fresh\n */\nclass G {}\n',
			okText(SetDoc.setDoc('/** old doc */class G {}\n', 1, 15, 'fresh', true, new HaxeQueryPlugin()))
		);
	}

	/**
	 * A doc block on the line of the declaration above documents that one, whatever plain comment follows it:
	 * the declaration below has no doc, and gets its own.
	 */
	@:pin('control')
	@:killer('M-SET-DOC-TRAILING-DOC-TAKEN')
	public function testKeepsATrailingDocOfTheDeclarationAbove(): Void {
		final above: String = 'class A {} /** about A */ // note\n\n';
		Assert.equals(
			'$above/**\n * fresh\n */\nclass G {}\n',
			okText(SetDoc.setDoc('${above}class G {}\n', 3, 1, 'fresh', true, new HaxeQueryPlugin()))
		);
	}

	/**
	 * A trailing newline in the doc text (the artifact every heredoc / stdin
	 * payload carries) must not become a blank ` *` line before the comment
	 * close — the output equals the trimmed payload's output.
	 */
	public function testTrailingNewlineEqualsTrimmed(): Void {
		final src: String = 'package p;\nclass C {\n\tpublic function f(): Int return 1;\n}';
		final plain: String = okText(SetDoc.setDoc(src, 3, 2, 'Returns one.', true, new HaxeQueryPlugin()));
		final trailing: String = okText(SetDoc.setDoc(src, 3, 2, 'Returns one.\n', true, new HaxeQueryPlugin()));
		Assert.equals(plain, trailing);
	}

	/**
	 * A leading newline in the doc text must not become a blank ` *` line
	 * after the comment open — the output equals the trimmed payload's output.
	 */
	public function testLeadingNewlineEqualsTrimmed(): Void {
		final src: String = 'package p;\nclass C {\n\tpublic function f(): Int return 1;\n}';
		final plain: String = okText(SetDoc.setDoc(src, 3, 2, 'Returns one.', true, new HaxeQueryPlugin()));
		final leading: String = okText(SetDoc.setDoc(src, 3, 2, '\nReturns one.', true, new HaxeQueryPlugin()));
		Assert.equals(plain, leading);
	}

	/**
	 * Trimming is edge-only: an INTERNAL blank line (a paragraph break) is kept
	 * while the trailing heredoc newline is still dropped.
	 */
	public function testTrailingNewlineAfterParagraphsEqualsTrimmed(): Void {
		final src: String = 'package p;\nclass C {\n\tpublic function f(): Int return 1;\n}';
		final plain: String = okText(SetDoc.setDoc(src, 3, 2, 'First.\n\nSecond.', true, new HaxeQueryPlugin()));
		final trailing: String = okText(SetDoc.setDoc(src, 3, 2, 'First.\n\nSecond.\n', true, new HaxeQueryPlugin()));
		Assert.equals(plain, trailing);
		Assert.isTrue(plain.contains('First.'));
		Assert.isTrue(plain.contains('Second.'));
	}

	/**
	 * A `final class` doc set from a cursor on the `class` keyword (where a
	 * `--select ClassDecl:C` / `ClassForm:C` resolves) must land before `final`
	 * — today the splice falls INSIDE the `FinalDecl` (between `final` and
	 * `class`) and the writer silently drops it, yielding a byte-identical
	 * "success".
	 */
	public function testFinalClassDocFromClassFormCursor(): Void {
		final src: String = 'package p;\nfinal class C {\n\tpublic function new() {}\n}';
		final text: String = okText(SetDoc.setDoc(src, 2, 7, 'Doc for C.', true, new HaxeQueryPlugin()));
		Assert.isTrue(text.contains('Doc for C.'));
	}

	/**
	 * Re-setting the byte-identical doc is a no-change edit and reports `Err`
	 * (the silent-drop guard) — a caller learns the truth instead of a
	 * successful-looking write.
	 */
	public function testIdenticalDocIsNoChangeErr(): Void {
		final src: String = 'package p;\nclass C {\n\tpublic function f(): Int return 1;\n}';
		final once: String = okText(SetDoc.setDoc(src, 3, 2, 'Returns one.', true, new HaxeQueryPlugin()));
		// Locate the declaration structurally — `reformat` reflows lines both
		// before AND after the target, so a line-delta formula lands elsewhere.
		final lines: Array<String> = once.split('\n');
		final fnLine: Int = [ for (i in 0...lines.length) if (lines[i].contains('function f')) i + 1 ][0];
		final res: EditResult = SetDoc.setDoc(once, fnLine, 2, 'Returns one.', true, new HaxeQueryPlugin());
		Assert.isTrue(errMessage(res).contains('no change'));
	}

	/** The same no-op without `reformat`, where the source itself is the baseline. */
	public function testIdenticalDocInACanonicalFileIsNoChangeErr(): Void {
		final src: String = 'package p;\n\nclass C {\n\n\t/**\n\t * Returns one.\n\t */\n\tfunction f():Int\n\t\treturn 1;\n\n}\n';
		Assert.isTrue(errMessage(SetDoc.setDoc(src, 8, 2, 'Returns one.', false, new HaxeQueryPlugin())).contains('no change'));
	}

	/** Under `reformat` the reflow of a drifted file is no change to the doc: an identical one is still a no-op. */
	public function testIdenticalDocInADriftedFileIsNoChangeErr(): Void {
		final src: String = 'package p;\nclass C {\n\t/**\n\t * Returns one.\n\t */\n\tpublic function f(): Int return 1;\n}';
		Assert.isTrue(errMessage(SetDoc.setDoc(src, 6, 2, 'Returns one.', true, new HaxeQueryPlugin())).contains('no change'));
	}

	/**
	 * The doc of a modifier-less sole member of a class stays ON THE MEMBER —
	 * the decl-wrapper lift must not climb from a member to its enclosing
	 * class just because the class has a single child (regression guard for
	 * the identity-scoped lift).
	 */
	public function testSingleMemberClassMemberDocStaysOnMember(): Void {
		final src: String = 'package p;\nclass C {\n\tfunction f(): Int return 1;\n}';
		final text: String = okText(SetDoc.setDoc(src, 3, 2, 'Member doc.', true, new HaxeQueryPlugin()));
		Assert.isTrue(text.contains('Member doc.'));
		Assert.isTrue(text.indexOf('class C') < text.indexOf('Member doc.'));
	}

	/**
	 * A cursor on a plain expression (no doc slot anywhere above it) must NOT
	 * report a successful write while the writer drops the comment — under
	 * `reformat` the no-op guard compares against the reformatted baseline, so
	 * reflow noise cannot mask the drop.
	 */
	public function testUnattachableExpressionPositionIsErr(): Void {
		final src: String = 'package p;\nclass C {\n\tfunction f(): Void {\n\t\tvar x = !y;\n\t}\n}';
		Assert.isTrue(isErr(SetDoc.setDoc(src, 4, 12, 'Doc for y.', true, new HaxeQueryPlugin())));
	}

	/**
	 * A doc whose TEXT contains a backticked block-comment opener is ONE comment token, so
	 * the WHOLE doc is replaced. The lexical scan this used to do spliced the new text after
	 * that literal, leaving the old prefix in place.
	 */
	public function testReplacesDocContainingBlockOpener(): Void {
		final text: String = okText(SetDoc.setDoc(openerDocSource(), 6, 2, 'Replaced one-liner.', true, new HaxeQueryPlugin()));
		Assert.isTrue(text.contains('Replaced one-liner.'), text);
		Assert.isFalse(text.contains('Whether the gap'), text);
		Assert.equals(1, occurrences(text, '/**'), text);
	}

	/** Replacing the same doc twice converges — the first pass leaves nothing for the second to re-splice. */
	public function testReplaceDocContainingBlockOpenerIsIdempotent(): Void {
		final once: String = okText(SetDoc.setDoc(openerDocSource(), 6, 2, 'Replaced one-liner.', true, new HaxeQueryPlugin()));
		// Canonicalisation may reflow the header, so re-locate the member rather than
		// reusing the first pass's coordinates.
		final res: EditResult = SetDoc.setDoc(
			once, lineOf(once, 'public function f'), 2, 'Replaced one-liner.', true, new HaxeQueryPlugin()
		);
		// A byte-identical result is reported as a no-op `Err` by design; either way the
		// source must not grow a second doc.
		final twice: String = isErr(res) ? once : okText(res);
		Assert.equals(once, twice);
		Assert.equals(1, occurrences(twice, '/**'), twice);
	}

	/**
	 * The doc slot opens at the RUN start, not at the addressed element's. Addressed at
	 * the SECOND annotation of a run, the slot used to begin BETWEEN the two annotations
	 * — so the block landed there, under the existing one, and the declaration ended up
	 * with the stacked pair `fragmented-doc-comment` reports instead of a replaced doc.
	 * The single-annotation case cannot see it: there the two starts coincide.
	 */
	public function testDocOnASecondAnnotationReplacesTheRunsDoc(): Void {
		final src: String = '/**\n * Old doc.\n */\n@:keep\n@:access(foo.Bar)\nclass C {\n\tfunction f(): Int return 1;\n}';
		final text: String = okText(SetDoc.setDoc(src, 5, 1, 'New doc.', true, new HaxeQueryPlugin()));
		Assert.equals(1, occurrences(text, '/**'));
		Assert.isTrue(text.contains('New doc.') && !text.contains('Old doc.'));
		Assert.isTrue(text.indexOf('New doc.') < text.indexOf('@:keep'));
	}

	/** A doc'd member whose doc text carries a backticked block-comment opener. */
	private inline function openerDocSource(): String {
		return 'package p;\nclass C {\n\t/**\n\t * Whether the gap holds a `//` or `/*` opener.\n\t */\n'
			+ '\tpublic function f(): Int return 1;\n}';
	}

	/** The 1-based line number of the first line containing `needle`. */
	private function lineOf(text: String, needle: String): Int {
		final lines: Array<String> = text.split('\n');
		for (i in 0...lines.length) if (lines[i].indexOf(needle) >= 0) return i + 1;
		return 1;
	}

	/** Count non-overlapping occurrences of `needle` in `text`. */
	private function occurrences(text: String, needle: String): Int {
		var count: Int = 0;
		var at: Int = text.indexOf(needle);
		while (at >= 0) {
			count++;
			at = text.indexOf(needle, at + needle.length);
		}
		return count;
	}

	private function okText(res: EditResult): String {
		return switch res {
			case Ok(text): text;
			case Err(message):
				Assert.fail('expected Ok, got Err: $message');
				'';
		};
	}

	private function isErr(res: EditResult): Bool {
		return switch res {
			case Ok(_): false;
			case Err(_): true;
		};
	}

	/**
	 * The `Err` payload of `res` — fails the test when `res` is `Ok`.
	 */
	private function errMessage(res: EditResult): String {
		return switch res {
			case Ok(_):
				Assert.fail('expected Err, got Ok');
				'';
			case Err(message): message;
		};
	}

}
