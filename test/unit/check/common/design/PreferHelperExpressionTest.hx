package unit.check.common.design;

import anyparse.check.Check.FixEdit;
import anyparse.check.LintConfig;
import anyparse.check.SourceEntry;
import anyparse.check.common.design.PreferHelper;
import anyparse.query.CanonicalEdit;

/**
 * The `prefer-helper` check on an EXPRESSION template: a marked helper whose body is one value return, as an expression
 * body or a block, matches its value inlined at any expression position (an `if` condition, the left operands of a longer
 * `&&`, a ternary's condition) and the fix is the bare call. A bound that differs, a commuted or trailing shape and an
 * impure argument decline, and so do a parameter read only where it may go unevaluated bound to a faulting value, a write
 * target and a case pattern; a helper returning one leaf or one parameter alone is no template. No template's body is a
 * site, a group holding nothing but the copy goes with it, and a site in the helper's own type calls it bare.
 */
class PreferHelperExpressionTest extends Test {

	/** An expression-bodied predicate and its block-bodied twin. */
	private static final CHARS: String = 'package util;\n\nclass Chars {\n\t@:preferHelper\n'
		+ '\tpublic static function isUpper(c:Int):Bool\n\t\treturn c >= "A".code && c <= "Z".code;\n\n\t@:preferHelper\n'
		+ '\tpublic static function isDigit(c:Int):Bool {\n\t\treturn c >= "0".code && c <= "9".code;\n\t}\n}\n';

	/** A helper returning its parameter alone, and one returning a literal. */
	private static final SAME: String = 'package util;\n\nclass Chars {\n\t@:preferHelper\n\tpublic static function same(c:Int):Int\n'
		+ '\t\treturn c;\n\n\t@:preferHelper\n\tpublic static function port():Int\n\t\treturn 8080;\n}\n';

	/** Helpers reading a parameter only where the copy may not evaluate it: a right operand, a ternary branch. */
	private static final GUARDED: String = 'package util;\n\nclass Chars {\n\t@:preferHelper\n'
		+ '\tpublic static function nonEmpty(s:String, len:Int):Bool\n\t\treturn s != null && len > 0;\n\n\t@:preferHelper\n'
		+ '\tpublic static function pick(c:Bool, a:Int, b:Int):Int\n\t\treturn c ? a : b;\n\n\t@:preferHelper\n'
		+ '\tpublic static function hasLength(s:String, len:Int):Bool\n\t\treturn len > 0 && s != null;\n}\n';

	/** Helpers whose value may also stand where no call can: an assignment target, a case pattern. */
	private static final ACCESS: String = 'package util;\n\nclass Chars {\n\t@:preferHelper\n'
		+ '\tpublic static function at(a:Array<Int>, i:Int):Int\n\t\treturn a[i + 1];\n\n\t@:preferHelper\n'
		+ '\tpublic static function sum(a:Int, b:Int):Int\n\t\treturn a + b * 2;\n}\n';

	private static final CONFIG: String = '{"rules":{"prefer-helper":{"marker":"@:preferHelper"}}}';
	private static final UPPER: String = 'c >= "A".code && c <= "Z".code';

	/** A letter template spelling the lower range it shares with the lower template, and an unmarked helper that copies it. */
	private static final LETTERS: String = 'package util;\n\nclass Chars {\n\t@:preferHelper\n'
		+ '\tpublic static function isLower(c:Int):Bool\n\t\treturn c >= "a".code && c <= "z".code;\n\n'
		+ '\t@:preferHelper\n\tpublic static function isLetter(c:Int):Bool\n\t\treturn ('
		+ 'c >= "a".code && c <= "z".code) || (c >= "A".code && c <= "Z".code);\n\n\tpublic static '
		+ 'function isWord(c:Int):Bool\n\t\treturn c >= "a".code && c <= "z".code || c == "_".code;\n}\n';

	@:pin('control')
	@:killer('M-PREFER-HELPER-EXPRESSION-TEMPLATE')
	public function testAPredicateInlinedInAnIfBecomesTheCall(): Void {
		final vs: Array<Violation> = violationsOf(user('if ($UPPER) return 1;\n\t\treturn 0;'));
		Assert.equals(1, vs.length);
		Assert.isTrue(vs.length == 1 && vs[0].message.indexOf('util.Chars.isUpper(c)') != -1, vs.map(v -> v.message).join('\n'));
		final out: String = fixResultOf(user('if ($UPPER) return 1;\n\t\treturn 0;'));
		Assert.isTrue(out.indexOf('\t\tif (Chars.isUpper(c)) return 1;\n') != -1, out);
		Assert.isTrue(out.indexOf('import util.Chars;\n') != -1, out);
	}

	@:pin('control')
	@:killer('M-PREFER-HELPER-EXPRESSION-BARE-CALL')
	public function testTheCallReplacesTheLeftOperandsOfALongerAnd(): Void {
		Assert.equals('Chars.isUpper(c)', onlyEditText(user('if ($UPPER && o) return 1;\n\t\treturn 0;')));
		final out: String = fixResultOf(user('if ($UPPER && o) return 1;\n\t\treturn 0;'));
		Assert.isTrue(out.indexOf('\t\tif (Chars.isUpper(c) && o) return 1;\n') != -1, out);
	}

	public function testATernaryConditionBecomesTheCall(): Void {
		final out: String = fixResultOf(user('return $UPPER ? 1 : 0;'));
		Assert.isTrue(out.indexOf('\t\treturn Chars.isUpper(c) ? 1 : 0;\n') != -1, out);
	}

	/** A block body holding only `return <expr>;` is the same expression template. */
	public function testABlockBodyReturningOneValueIsAnExpressionTemplate(): Void {
		Assert.equals('Chars.isDigit(c)', onlyEditText(user('while (c >= "0".code && c <= "9".code) c++;\n\t\treturn c;')));
	}

	@:pin('guard')
	public function testABoundThatDiffersDeclines(): Void {
		Assert.equals(0, violationsOf(user('if (c >= "A".code && c <= "Y".code) return 1;\n\t\treturn 0;')).length);
	}

	/** The matcher does not normalise: a trailing `&&` operand nests the copy's own, a flipped comparison is another shape. */
	@:pin('guard')
	public function testAnotherShapeOfTheSamePredicateDeclines(): Void {
		Assert.equals(0, violationsOf(user('if (o && $UPPER) return 1;\n\t\treturn 0;')).length);
		Assert.equals(0, violationsOf(user('if (c >= "A".code && "Z".code >= c) return 1;\n\t\treturn 0;')).length);
	}

	/** The copy reads `s.charCodeAt(i++)` twice, the call once. */
	@:pin('guard')
	public function testAnImpureArgumentDeclines(): Void {
		Assert.equals(
			0, violationsOf(user('if (s.charCodeAt(i++) >= "A".code && s.charCodeAt(i++) <= "Z".code) return 1;\n\t\treturn 0;')).length
		);
	}

	/** The call replaces the expression's own bytes only, so a comment after it on its line stays and does not decline. */
	@:pin('control')
	@:killer('M-PREFER-HELPER-EXPRESSION-COMMENT')
	public function testACommentAfterTheExpressionKeepsTheSite(): Void {
		Assert.equals(1, violationsOf(user('if ($UPPER) return 1; // upper\n\t\treturn 0;')).length);
	}

	/** A value that is one parameter or one literal alone would match every such expression of the project. */
	@:pin('control')
	@:killer('M-PREFER-HELPER-BARE-HOLE')
	public function testAHelperReturningALeafAloneIsNoTemplate(): Void {
		final notes: Array<ConfigNote> = [];
		Assert.equals(0, violationsOf(user('trace(8080);\n\t\treturn c + 1;', SAME), notes).length);
		final said: String = notes.map(n -> n.message).join('\n');
		Assert.isTrue(said.indexOf('util.Chars.same is no template: its value is one leaf or one parameter alone') != -1, said);
		Assert.isTrue(said.indexOf('util.Chars.port is no template: its value is one leaf or one parameter alone') != -1, said);
	}

	/**
	 * The copy reads `s.length` only once `s != null` held, `xs[i]` only on its branch; the call evaluates both always, so a
	 * parameter read only there binds a plain value only. The same pure read where the copy always evaluates it is a site,
	 * and so is a plain value in the guarded place.
	 */
	@:pin('control')
	@:killer('M-PREFER-HELPER-CONDITIONAL-READ')
	public function testAParameterReadOnlyWhereItMayGoUnevaluatedBindsAPlainValueOnly(): Void {
		Assert.equals(0, violationsOf(std('if (s != null && s.length > 0) return 1;\n\t\treturn 0;')).length);
		Assert.equals(0, violationsOf(std('return i < xs.length ? xs[i] : 0;')).length);
		Assert.equals(1, violationsOf(std('if (s.length > 0 && s != null) return 1;\n\t\treturn 0;')).length);
		Assert.equals(1, violationsOf(std('if (s != null && i > 0) return 1;\n\t\treturn 0;')).length);
	}

	/** A call is no assignment target nor increment operand; the read beside them stays a site. */
	@:pin('control')
	@:killer('M-PREFER-HELPER-WRITE-TARGET')
	public function testAWriteTargetIsNoSite(): Void {
		final vs: Array<Violation> = violationsOf(
			user('xs[i + 1] = 5;\n\t\txs[i + 1]++;\n\t\txs[i + 1] += 2;\n\t\treturn xs[i + 1];', ACCESS)
		);
		Assert.equals(1, vs.length);
		final out: String = fixResultOf(user('xs[i + 1] = 5;\n\t\txs[i + 1]++;\n\t\txs[i + 1] += 2;\n\t\treturn xs[i + 1];', ACCESS));
		Assert.isTrue(out.indexOf('xs[i + 1] = 5;') != -1 && out.indexOf('return Chars.at(xs, i);') != -1, out);
	}

	/** A call in a case pattern is an extractor, not the value the copy matched; the return after the switch stays a site. */
	@:pin('control')
	@:killer('M-PREFER-HELPER-CASE-PATTERN')
	public function testACasePatternIsNoSite(): Void {
		final vs: Array<Violation> = violationsOf(
			user('switch (i) {\n\t\t\tcase 1 + 2 * 2: return 1;\n\t\t\tcase _:\n\t\t}\n\t\treturn i + c * 2;', ACCESS)
		);
		Assert.equals(1, vs.length);
		final out: String = fixResultOf(
			user('switch (i) {\n\t\t\tcase 1 + 2 * 2: return 1;\n\t\t\tcase _:\n\t\t}\n\t\treturn i + c * 2;', ACCESS)
		);
		Assert.isTrue(out.indexOf('case 1 + 2 * 2:') != -1 && out.indexOf('return Chars.sum(i, c);') != -1, out);
	}

	/** A template's body is no site of another template, while an unmarked helper of the same file still is. */
	@:pin('control')
	@:killer('M-PREFER-HELPER-OTHER-TEMPLATE-BODY')
	public function testAnotherTemplatesBodyIsNoSite(): Void {
		final files: Array<SourceEntry> = user(
			'if ((c >= "a".code && c <= "z".code) || (c >= "A".code && c <= "Z".code)) return 1;\n\t\treturn 0;', LETTERS
		);
		final vs: Array<Violation> = violationsOf(files);
		final helperSites: Array<Violation> = vs.filter(v -> v.file == 'util/Chars.hx');
		Assert.equals(1, helperSites.length, vs.map(v -> '${v.file}:${v.span.from} ${v.message}').join('\n'));
		Assert.isTrue(
			helperSites.length == 1 && helperSites[0].message.indexOf('util.Chars.isLower(c)') != -1, vs.map(v -> v.message).join('\n')
		);
		final userSites: Array<Violation> = vs.filter(v -> v.file == 'app/User.hx');
		Assert.isTrue(
			userSites.length == 1 && userSites[0].message.indexOf('util.Chars.isLetter(c)') != -1, vs.map(v -> v.message).join('\n')
		);
	}

	/** A group holding nothing but the copy goes with it, since the call needs no grouping; a group holding more stays. */
	@:pin('control')
	@:killer('M-PREFER-HELPER-GROUP-SPAN')
	public function testAGroupHoldingOnlyTheCopyGoesWithIt(): Void {
		final alone: String = fixResultOf(user('if (o || (($UPPER))) return 1;\n\t\treturn 0;'));
		Assert.isTrue(alone.indexOf('\t\tif (o || Chars.isUpper(c)) return 1;\n') != -1, alone);
		final more: String = fixResultOf(user('if (($UPPER && o)) return 1;\n\t\treturn 0;'));
		Assert.isTrue(more.indexOf('\t\tif ((Chars.isUpper(c) && o)) return 1;\n') != -1, more);
	}

	/** A site inside the helper's own type calls it bare: no type name, no import, no `using` of the type itself. */
	@:pin('control')
	@:killer('M-PREFER-HELPER-BARE-OWN-TYPE')
	public function testASiteInTheHelpersOwnTypeCallsItBare(): Void {
		final out: String = fixResultOf([{ file: 'util/Chars.hx', source: LETTERS }]);
		Assert.isTrue(out.indexOf('\t\treturn isLower(c) || c == "_".code;\n') != -1, out);
		Assert.isTrue(out.indexOf('import ') == -1 && out.indexOf('using ') == -1, out);
	}

	/** An inner copy's group starts where the outer copy does: the outer template, the longer site, wins. */
	@:pin('control')
	@:killer('M-PREFER-HELPER-LONGER-AT-ONE-START')
	public function testTheOuterTemplateWinsOverTheGroupOfAnInnerCopy(): Void {
		final out: String = fixResultOf(
			user('if ((c >= "a".code && c <= "z".code) || (c >= "A".code && c <= "Z".code)) return 1;\n\t\treturn 0;', LETTERS)
		);
		Assert.isTrue(out.indexOf('\t\tif (Chars.isLetter(c)) return 1;\n') != -1, out);
	}

	/** A group a token of its owning construct abuts stays, since without it the call would weld onto `cast`. */
	@:pin('control')
	@:killer('M-PREFER-HELPER-OWNER-ABUTS')
	public function testAGroupItsOwnerAbutsStaysAroundTheCall(): Void {
		final out: String = fixResultOf(user('final b:Bool = cast($UPPER);\n\t\treturn b || o ? 1 : 0;'));
		Assert.isTrue(out.indexOf('\t\tfinal b:Bool = cast(Chars.isUpper(c));\n') != -1, out);
	}

	/** Storage handed to target code is no value a call can stand for; the read beside it stays a site. */
	@:pin('control')
	@:killer('M-PREFER-HELPER-WRITE-TARGET')
	public function testStorageHandedToUnseenCodeIsNoSite(): Void {
		final source: Array<SourceEntry> = user(
			"js.Syntax.code('{0} = 5', xs[i + 1]);\n\t\tcpp.Pointer.addressOf(xs[i + 1]);\n\t\treturn xs[i + 1];", ACCESS
		);
		Assert.equals(1, violationsOf(source).length);
		final out: String = fixResultOf(source);
		Assert.isTrue(out.indexOf('addressOf(xs[i + 1])') != -1 && out.indexOf('return Chars.at(xs, i);') != -1, out);
	}

	/** The fixture set: the user file first (its findings are the ones fixed), then the helpers. */
	private function user(body: String, ?helpers: String): Array<SourceEntry> {
		final source: String = 'package app;\n\nclass User {\n\tpublic function new() {}\n\n'
			+ '\tfunction f(c:Int, o:Bool, s:String, i:Int, xs:Array<Int>):Int {\n\t\t$body\n\t}\n}\n';
		return [
			{ file: 'app/User.hx', source: source },
			{ file: 'util/Chars.hx', source: helpers ?? CHARS }
		];
	}

	/** `notes`, when given, collects the rule's config diagnostics. */
	private function violationsOf(files: Array<SourceEntry>, ?notes: Array<ConfigNote>): Array<Violation> {
		final rule: PreferHelper = check();
		rule.setConfigNotes(notes);
		return CheckFixture.violationsIn(rule, files, null, resolver());
	}

	private function editsOf(files: Array<SourceEntry>): Array<FixEdit> {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final rule: PreferHelper = check();
		final own: Array<Violation> = CheckFixture.violationsIn(rule, files, plugin, resolver()).filter(v -> v.file == files[0].file);
		return own.length == 0 ? [] : rule.fix(files[0].source, own, plugin, CheckFixture.index(files, plugin));
	}

	/** The call edit alone, without the import riding on it. */
	private function onlyEditText(files: Array<SourceEntry>): String {
		final calls: Array<FixEdit> = editsOf(files).filter(e -> e.text.indexOf('import ') == -1);
		Assert.equals(1, calls.length);
		return calls.length == 1 ? calls[0].text : '';
	}

	/** `files[0]` with its own findings fixed, canonicalised without reformatting, as `apq lint --fix` writes it. */
	private function fixResultOf(files: Array<SourceEntry>): String {
		switch CanonicalEdit.canonicalize(files[0].source, editsOf(files), false, new HaxeQueryPlugin()) {
			case Ok(text):
				return text;
			case Err(message):
				Assert.fail('canonicalize Err: $message');
		}
		return '';
	}

	private function check(): PreferHelper {
		final rule: PreferHelper = new PreferHelper();
		rule.setConfigResolver(resolver());
		return rule;
	}

	/** The guarded helpers over a user file whose `String` and `Array` resolve, so a field or index read of them is pure. */
	private function std(body: String): Array<SourceEntry> {
		return user(body, GUARDED)
			.concat([
				{ file: 'String.hx', source: 'extern class String { var length(default, null):Int; }' },
				{ file: 'Array.hx', source: 'extern class Array<T> { var length(default, null):Int; }' }
			]);
	}

	private static function resolver(): (String) -> LintConfig {
		return _ -> LintConfig.parse(CONFIG);
	}

}
