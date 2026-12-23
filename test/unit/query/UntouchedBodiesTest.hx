package unit.query;

import anyparse.check.Check.FixEdit;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CanonicalEdit;
import anyparse.query.FormatFixedPoint;
import anyparse.query.UntouchedBodies;
import anyparse.runtime.Span;

using StringTools;

/**
 * `UntouchedBodies` and the fixed-point memo behind `CanonicalEdit.canonicalize`: an edit of a canonical file has the writer
 * lay out only what the edit reached, and the answer is the text a whole-file run gives.
 */
class UntouchedBodiesTest extends Test {

	/** A stated configuration that settles nothing, so a memo that lost it answers for the wrong one. */
	private static final STATED: String = '{}';

	/** A body no edit below reaches, long enough to be worth standing in for. */
	private static final FAR_BODY: String = '\t\tfinal total:Int = first() + second();\n\t\tfarCall(total);\n\t\treturn total;\n';

	private static final NEAR: String = '\tfunction near(a:Int):Int {\n\t\treturn a;\n\t}\n';
	private static final EDITED: String = '\tfunction edited(value:Int):Int {\n\t\tnearCall(value);\n\t\treturn value;\n\t}\n';
	private static final FAR: String = '\t/** Doc. */\n\tfunction far(b:Int):Int {\n$FAR_BODY\t}\n';

	/** Canonical under the grammar's defaults, with a short body, one to edit and a long one. */
	private static final SOURCE: String = classOf([NEAR, EDITED, FAR]);

	/** `SOURCE` with one more long body, for an edit set that reaches the first one too. */
	private static final LONGER: String = classOf([NEAR, EDITED, FAR, FAR.replace('far(', 'last(').replace('farCall', 'lastCall')]);

	/** The writer never sees the far body, and still answers the edited file whole. */
	@:pin('control')
	@:killer('M-UNTOUCHED-BODIES-ALL-REACHED')
	public function testAnUntouchedBodyIsNotLaidOutAgain(): Void {
		final written: Array<String> = [];
		final settled: Null<FormatFixedPointResult> = settle('nearCall(value);', 'nearCall(value , 1);', written);
		Assert.equals(whole('nearCall(value);', 'nearCall(value , 1);'), settled?.text);
		Assert.equals(1, settled?.rewrites);
		Assert.isTrue(written.length > 0);
		for (text in written) Assert.isFalse(text.contains('farCall'), text);
	}

	/** The declaration an edit reached goes to the writer with its own body, whatever part of it the edit changed. */
	@:pin('control')
	@:killer('M-UNTOUCHED-BODIES-NONE-REACHED')
	public function testAnEditedDeclarationKeepsItsBody(): Void {
		final written: Array<String> = [];
		// as long as what it replaces, so the declaration's offset alone does not tell the edited one apart
		final settled: Null<FormatFixedPointResult> = settle('edited(value:Int)', 'edited(other:Int)', written);
		Assert.equals(whole('edited(value:Int)', 'edited(other:Int)'), settled?.text);
		for (text in written) Assert.isTrue(text.contains('nearCall(value);'), text);
	}

	/** A modifier put ahead of a declaration is laid out with it, so it reaches the declaration too. */
	@:pin('control')
	@:killer('M-UNTOUCHED-BODIES-NONE-REACHED')
	public function testAnEditAheadOfADeclarationReachesIt(): Void {
		final written: Array<String> = [];
		final settled: Null<FormatFixedPointResult> = settle('/** Doc. */', '/** Other doc. */', written);
		Assert.equals(whole('/** Doc. */', '/** Other doc. */'), settled?.text);
		for (text in written) Assert.isTrue(text.contains('farCall') && !text.contains('nearCall'), text);
	}

	/** An untouched declaration that comes back changed proves nothing about its body, so the whole file is asked. */
	@:pin('control')
	@:killer('M-UNTOUCHED-BODIES-TRUST-PRINTED')
	public function testAMovedDeclarationIsDeclined(): Void {
		final settled: Null<FormatFixedPointResult> = settleWith(
			'nearCall(value);', 'other(value);', text -> text.replace('function far(b:Int)', 'function far(b: Int)')
		);
		Assert.isNull(settled);
	}

	/** A region fenced off from the writer may open or close in a body, so a file with one is written whole. */
	@:pin('control')
	@:killer('M-UNTOUCHED-BODIES-FENCE-IGNORED')
	public function testAFencedFileIsDeclined(): Void {
		final fenced: String = SOURCE.replace(
			'\t\tfarCall(total);\n', '\t\t// @formatter:off\n\t\tfarCall( total );\n\t\t// @formatter:on\n'
		);
		Assert.isNull(settleIn(fenced, 'nearCall(value);', 'other(value);', text -> text));
		Assert.isNull(settleIn(fenced, '// @formatter:off', '// plain', text -> text), 'an edit that opens the region up');
		Assert.isNull(
			settleWith('nearCall(value);', '// @formatter:off\n\t\tnearCall(value);\n\t\t// @formatter:on', text -> text),
			'an edit that fences one off'
		);
	}

	/** A text the writer refuses is left to the whole-file run, whose refusal names the reason. */
	public function testARefusalIsLeftToTheWholeFile(): Void {
		Assert.isNull(settleWith('nearCall(value);', 'other(value);', _ -> throw 'refused'));
	}

	/** A writer that never settles proves no text, so its last answer is not handed out as one. */
	public function testAnUnsettledTextIsDeclined(): Void {
		final settled: Null<FormatFixedPointResult> = settleWith(
			'nearCall(value);', 'other(value);',
			text -> text.contains('other') ? text.replace('other', 'third') : text.replace('third', 'other')
		);
		Assert.isNull(settled);
	}

	/** With no body to leave out the writer is not asked at all: the whole-file run is the same work. */
	public function testAFileWithNothingToLeaveOutIsNotWritten(): Void {
		final written: Array<String> = [];
		Assert.isNull(settleEdits(classOf([NEAR]), editOf(classOf([NEAR]), 'return a;', 'return a + 1;'), written));
		Assert.equals(0, written.length);
	}

	/** A function in an expression is laid out by what stands around it, so its body goes to the writer. */
	public function testAFunctionInAnExpressionIsLaidOutAgain(): Void {
		final field: String = '\tfinal handler = function(b) {\n\t\tfieldCall(b);\n\t\tfieldCall(b + 1);\n\t};\n';
		final source: String = classOf([field, NEAR, EDITED, FAR]);
		final written: Array<String> = [];
		final settled: Null<FormatFixedPointResult> = settleEdits(source, editOf(source, 'nearCall(value);', 'other(value);'), written);
		Assert.equals(source.replace('nearCall(value);', 'other(value);'), settled?.text);
		for (text in written) Assert.isTrue(text.contains('fieldCall(b + 1);') && !text.contains('farCall'), text);
	}

	/** The edits of one set arrive in any order; each reaches its own declaration. */
	public function testAnEditSetIsReadInSourceOrder(): Void {
		final written: Array<String> = [];
		final edits: Array<FixEdit> = editOf(LONGER, 'farCall', 'farCalm').concat(editOf(LONGER, 'nearCall', 'nearCalm'));
		final settled: Null<FormatFixedPointResult> = settleEdits(LONGER, edits, written);
		Assert.equals(LONGER.replace('farCall', 'farCalm').replace('nearCall', 'nearCalm'), settled?.text);
		for (text in written) Assert.isTrue(text.contains('farCalm') && text.contains('nearCalm') && !text.contains('lastCall'), text);
	}

	/** An insert right behind a declaration touches it and stands ahead of the next one, so it reaches both. */
	public function testAnInsertBehindADeclarationReachesBothNeighbours(): Void {
		final written: Array<String> = [];
		final at: Int = LONGER.indexOf(EDITED) + EDITED.length - 1;
		final settled: Null<FormatFixedPointResult> = settleEdits(LONGER, [{ span: new Span(at, at), text: ' // tail' }], written);
		Assert.equals('${LONGER.substring(0, at)} // tail${LONGER.substring(at)}', settled?.text);
		for (text in written) Assert.isTrue(text.contains('nearCall') && text.contains('farCall') && !text.contains('lastCall'), text);
	}

	/** The shortest body stands in for the others wherever it is in the file. */
	public function testTheShortestBodyStandsIn(): Void {
		final source: String = classOf([FAR, EDITED, NEAR]);
		final written: Array<String> = [];
		final settled: Null<FormatFixedPointResult> = settleEdits(source, editOf(source, 'nearCall', 'nearCalm'), written);
		Assert.equals(source.replace('nearCall', 'nearCalm'), settled?.text);
		for (text in written) Assert.isFalse(text.contains('farCall'), text);
	}

	/** Of an edited canonical text, `canonicalize` hands the writer only the reduced one. */
	@:pin('control')
	@:killer('M-CANONICALIZE-WRITES-WHOLE-TEXT')
	public function testCanonicalizeWritesTheReducedText(): Void {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		final settled: String = canonical(SOURCE, 'nearCall(value);', 'other(value);', plugin);
		Assert.equals(2, plugin.writerMemo.passes);
		final reduced: String = settled.replace(FAR_BODY, '\t\treturn a;\n');
		Assert.equals(reduced, plugin.writeRoundTrip(reduced, STATED));
		Assert.equals(2, plugin.writerMemo.passes, 'the reduced text is the one already written');
	}

	/** A source nobody proved canonical may be drifted in a body no edit reached, so it is written whole. */
	@:pin('control')
	@:killer('M-CANONICALIZE-TRUSTS-DRIFTED-SOURCE')
	public function testADriftedSourceIsReformattedWhole(): Void {
		final drifted: String = SOURCE.replace('farCall(total);', 'farCall( total );');
		switch CanonicalEdit.canonicalize(drifted, editOf(drifted, 'nearCall', 'nearCalm'), true, new HaxeQueryPlugin()) {
			case Ok(text):
				Assert.equals(SOURCE.replace('nearCall', 'nearCalm'), text);
			case Err(message):
				Assert.fail(message);
		}
	}

	/** The last answer of a writer that never settles is not remembered as a fixed point. */
	public function testAnUnsettledTextIsNoFixedPoint(): Void {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new OrphanInjectingPlugin('~', '~~'));
		switch CanonicalEdit.canonicalize(SOURCE, editOf(SOURCE, 'nearCall(value);', 'nearCall("~");'), false, plugin) {
			case Ok(text):
				Assert.fail(text);
			case Err(message):
				Assert.isTrue(message.contains('cannot settle'), message);
		}
		var tildes: String = '~';
		for (_ in 0...FormatFixedPoint.MAX_REWRITES + 1) {
			tildes += tildes;
			final answered: String = SOURCE.replace('nearCall(value);', 'nearCall("$tildes");');
			Assert.notEquals(answered, plugin.writeRoundTrip(answered));
		}
	}

	/** `canonicalize` hands the writer the gate's text and the reduced one, and an edit of its answer pays no second gate. */
	@:pin('control')
	@:killer('M-CANONICALIZE-FORGETS-FIXED-POINT')
	@:killer('M-WRITER-MEMO-FIXED-POINT-OFF')
	public function testAnEditOfASettledTextPaysNoGate(): Void {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		final once: String = canonical(SOURCE, 'nearCall(value);', 'other(value);', plugin);
		Assert.equals(2, plugin.writerMemo.passes);
		final twice: String = canonical(once, 'other(value);', 'third(value);', plugin);
		Assert.equals(3, plugin.writerMemo.passes);
		Assert.equals(SOURCE.replace('nearCall(value);', 'third(value);'), twice);
	}

	/** A memoised fixed point belongs to one writer configuration, and goes with its text. */
	@:pin('control')
	@:killer('M-WRITER-MEMO-TEXTS-KEPT')
	public function testAFixedPointIsForgottenWithItsText(): Void {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		final drifted: String = 'class C {   }\n';
		plugin.writerMemo.noteFixedPoint(drifted, null);
		Assert.equals(drifted, plugin.writeRoundTrip(drifted));
		Assert.notEquals(drifted, plugin.writeRoundTrip(drifted, '{"lineEnds":{"leftCurly":"after"}}'));
		plugin.retainSources([]);
		Assert.notEquals(drifted, plugin.writeRoundTrip(drifted));
	}

	/** A body that closes at another indentation is laid out for another place, so it stands in for none and nothing is written. */
	@:pin('control')
	@:killer('M-UNTOUCHED-BODIES-CLOSING-LINE-IGNORED')
	public function testAShorterBodyWithAnotherClosingLineIsNoStandIn(): Void {
		final edited: String = 'function edited(value:Int):Int {\n\tnearCall(value);\n\treturn value;\n}\n';
		final source: String = ['function tiny(a:Int):Int {\n\treturn a;\n}\n', edited, classOf([FAR])].join('\n');
		final written: Array<String> = [];
		Assert.isNull(settleEdits(source, editOf(source, 'nearCall(value);', 'other(value);'), written));
		Assert.equals(0, written.length);
	}

	/**
	 * The signature shares its line with a body's opening one, so a body
	 * that opens otherwise stands in for none and nothing is written.
	 */
	@:pin('control')
	@:killer('M-UNTOUCHED-BODIES-OPENING-LINE-IGNORED')
	public function testAShorterBodyWithAnotherOpeningLineIsNoStandIn(): Void {
		final source: String = classOf([NEAR, EDITED, FAR.replace('{\n', '{ // why\n')]);
		final written: Array<String> = [];
		Assert.isNull(settleEdits(source, editOf(source, 'nearCall(value);', 'other(value);'), written));
		Assert.equals(0, written.length);
	}

	private static function settle(from: String, to: String, written: Array<String>): Null<FormatFixedPointResult> {
		return settleEdits(SOURCE, editOf(SOURCE, from, to), written);
	}

	private static function settleWith(from: String, to: String, roundTrip: (String) -> Null<String>): Null<FormatFixedPointResult> {
		return settleIn(SOURCE, from, to, roundTrip);
	}

	private static function settleIn(
		source: String, from: String, to: String, roundTrip: (String) -> Null<String>
	): Null<FormatFixedPointResult> {
		return settleThrough(source, editOf(source, from, to), roundTrip);
	}

	private static function settleEdits(source: String, edits: Array<FixEdit>, written: Array<String>): Null<FormatFixedPointResult> {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		return settleThrough(source, edits, text -> {
			written.push(text);
			return plugin.writeRoundTrip(text);
		});
	}

	private static function settleThrough(
		source: String, edits: Array<FixEdit>, roundTrip: (String) -> Null<String>
	): Null<FormatFixedPointResult> {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		Assert.equals(source, plugin.writeRoundTrip(source), 'the fixture must be canonical');
		return UntouchedBodies.settle(source, edits, CanonicalEdit.applyEdits(source, edits), roundTrip, plugin);
	}

	private static function classOf(members: Array<String>): String {
		return 'class C {\n${members.join('\n')}}\n';
	}

	private static function whole(from: String, to: String): Null<String> {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		return FormatFixedPoint.run(text -> plugin.writeRoundTrip(text), SOURCE.replace(from, to)).text;
	}

	private static function canonical(source: String, from: String, to: String, plugin: CachingGrammarPlugin): String {
		return switch CanonicalEdit.canonicalize(source, editOf(source, from, to), false, plugin, STATED) {
			case Ok(text): text;
			case Err(message):
				Assert.fail(message);
				source;
		};
	}

	private static function editOf(source: String, from: String, to: String): Array<FixEdit> {
		final at: Int = source.indexOf(from);
		return [{ span: new Span(at, at + from.length), text: to }];
	}

}
