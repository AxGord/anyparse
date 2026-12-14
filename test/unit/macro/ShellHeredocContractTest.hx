package unit.macro;

import anyparse.runtime.AnchoredRegex;
import anyparse.runtime.DeferredBodies;
import anyparse.runtime.ParseError;
import anyparse.runtime.Parser;
import anyparse.runtime.StringInput;
import unit.macro.DeferredFixtureParsers.DeferredFixtureSpanParser;

/** An isolated generated grammar that queues bracketed declarations and drains them across a line break. */
@:nullSafety(Strict) final class ShellHeredocContractTest extends Test {

	@:pin('control')
	@:killer('M-DEFER-QUEUE')
	public function testGeneratedParsersKeepTheirOwnPendingDeclarations(): Void {
		final second: Parser = context(':[B]\nb\nB');
		final source: String = ':[A]\na\nA';
		final input: DeferredFixtureInput = new DeferredFixtureInput(source, source.indexOf('\n'), () -> {
			Assert.equals('B', fastBatch(DeferredFixtureParsers.parseWith(second)).bodies[0].delimiter);
		});
		final first: Parser = new Parser(input);
		Assert.equals('A', fastBatch(DeferredFixtureParsers.parseWith(first)).bodies[0].delimiter);
		Assert.isTrue(input.entered);
		Assert.equals(0, first.errors.length);
		Assert.equals(0, second.errors.length);
	}

	@:pin('control')
	@:killer('M-DEFER-FIFO')
	public function testBodiesAreConsumedInDeclarationOrder(): Void {
		final source: String = ':[A][+B]\r\none\r\nA\r\n B\r\n\tB';
		final batch: DeferredBatch = fastBatch(DeferredFixtureParsers.parse(source));
		Assert.equals('\r\none\r\nA\r\n B\r\n\tB', batch.raw);
		Assert.same(['A', 'B'], batch.bodies.map(body -> body.delimiter));
		Assert.equals('one\r\n', source.substring(batch.bodies[0].body.from, batch.bodies[0].body.to));
		Assert.equals(' B\r\n', source.substring(batch.bodies[1].body.from, batch.bodies[1].body.to));
	}

	@:pin('control')
	@:killer('M-DEFER-EXACT')
	public function testLiteralDelimiterMatchesAWholeRecord(): Void {
		final source: String = ':[A.*]\nAX\nA.*suffix\nA.*';
		final batch: DeferredBatch = fastBatch(DeferredFixtureParsers.parse(source));
		Assert.equals('AX\nA.*suffix\n', source.substring(batch.bodies[0].body.from, batch.bodies[0].body.to));
		Assert.equals(source.lastIndexOf('A.*'), batch.bodies[0].terminator?.from);
	}

	@:pin('control')
	@:killer('M-DEFER-SPAN')
	public function testBatchAndTerminatorSpansUseInputOffsets(): Void {
		final source: String = ':[+A]\r\nvalue\r\n\tA\r\n';
		switch DeferredFixtureSpanParser.parse(source) {
			case Direct(line, span):
				final batch: DeferredBatch = line.batch;
				Assert.equals(0, span.from);
				Assert.equals(source.length, span.to);
				Assert.equals(source.indexOf('\r\n'), batch.span.from);
				Assert.equals(source.length, batch.span.to);
				Assert.equals(source.indexOf('value'), batch.bodies[0].body.from);
				Assert.equals(source.indexOf('\t'), batch.bodies[0].body.to);
				Assert.equals(source.indexOf('\t'), batch.bodies[0].terminator?.from);
				Assert.equals(source.length, batch.bodies[0].terminator?.to);
			case _:
				Assert.fail('expected a direct batch');
		}
	}

	@:pin('control')
	@:killer('M-DEFER-REWIND')
	public function testFailedAlternativeRollsBackItsDeclaration(): Void {
		switch DeferredFixtureParsers.parse('^[A]\n') {
			case EnqueueFallback(line):
				final batch: DeferredBatch = line.batch;
				Assert.equals(0, batch.bodies.length);
				Assert.equals('\n', batch.raw);
			case _:
				Assert.fail('expected the fallback without a declaration');
		}
	}

	@:pin('control')
	@:killer('M-DEFER-REWIND')
	public function testFailedAlternativeRollsBackItsRecoveredError(): Void {
		final ctx: Parser = context('~[A]\nunfinished');
		switch DeferredFixtureSpanParser.parseWith(ctx) {
			case DiscardFallback(rest, _):
				Assert.equals('[A]\nunfinished', (rest: String));
				Assert.equals(0, ctx.errors.length);
			case _:
				Assert.fail('expected the fallback with no deferred body');
		}
	}

	@:pin('control')
	@:killer('M-DEFER-REWIND')
	public function testFailedDrainRestoresAQueueFromBeforeTheAlternative(): Void {
		final source: String = '@[A]\ntext\nXA';
		switch DeferredFixtureParsers.parse(source) {
			case Retained({ drain: Accepted(value) }):
				final batch: DeferredBatch = value;
				Assert.equals('XA', batch.bodies[0].delimiter);
				Assert.equals('text\n', source.substring(batch.bodies[0].body.from, batch.bodies[0].body.to));
			case _:
				Assert.fail('expected a drain of the restored queue');
		}
	}

	@:pin('control')
	@:killer('M-DEFER-MEMO-KEY')
	public function testMemoPartitionsTheSameCursorByPendingDelimiters(): Void {
		final source: String = '=[A]\nXA\nA\n';
		final batch: DeferredBatch = fastBatch(DeferredFixtureParsers.parse(source));
		Assert.equals('A', batch.bodies[0].delimiter);
		Assert.equals('XA\n', source.substring(batch.bodies[0].body.from, batch.bodies[0].body.to));
	}

	@:pin('control')
	@:killer('M-DEFER-MEMO-REPLAY')
	public function testMemoReplaysBothDeclarationAndDrainEffects(): Void {
		final direct: Parser = context(':[A]\nunfinished');
		DeferredFixtureSpanParser.parseWith(direct);
		final replay: Parser = context('+[A]\nunfinished');
		switch DeferredFixtureSpanParser.parseWith(replay) {
			case Replay(line, _):
				final batch: DeferredBatch = line.batch;
				Assert.equals('A', batch.bodies[0].delimiter);
				Assert.equals(direct.memoRuns, replay.memoRuns);
				Assert.equals(1, replay.errors.length);
				Assert.equals('A', replay.errors[0].expected);
			case _:
				Assert.fail('expected the memoized fallback');
		}
	}

	@:pin('control')
	@:killer('M-DEFER-EOF')
	@:killer('M-DEFER-PUBLISH')
	public function testTolerantEofReturnsRangesAndOneErrorPerPendingBody(): Void {
		final source: String = ':[A][B]\nunfinished';
		final ctx: Parser = context(source);
		switch DeferredFixtureSpanParser.parseWith(ctx) {
			case Direct(line, _):
				final batch: DeferredBatch = line.batch;
				Assert.equals(source.indexOf('unfinished'), batch.bodies[0].body.from);
				Assert.equals(source.length, batch.bodies[0].body.to);
				Assert.isNull(batch.bodies[0].terminator);
				Assert.equals(source.length, batch.bodies[1].body.from);
				Assert.equals(source.length, batch.bodies[1].body.to);
				Assert.isNull(batch.bodies[1].terminator);
				Assert.same(['A', 'B'], ctx.errors.map(error -> error.expected));
				Assert.equals(batch.bodies[0].body.from, ctx.errors[0].span.from);
				Assert.equals(batch.bodies[1].body.to, ctx.errors[1].span.to);
				Assert.isNull(ctx.deferred);
			case _:
				Assert.fail('expected a partial direct batch');
		}
	}

	@:pin('control')
	@:killer('M-DEFER-EOF')
	public function testTolerantEofBeforeTheTriggerStillReportsThePendingBody(): Void {
		final source: String = ':[A]';
		final ctx: Parser = context(source);
		switch DeferredFixtureSpanParser.parseWith(ctx) {
			case Direct(line, _):
				final batch: DeferredBatch = line.batch;
				Assert.equals(source.length, batch.bodies[0].body.from);
				Assert.equals(source.length, batch.bodies[0].body.to);
				Assert.equals('A', ctx.errors[0].expected);
			case _:
				Assert.fail('expected an empty partial body');
		}
	}

	@:pin('control')
	@:killer('M-DEFER-FAST')
	public function testFastRejectsAnUnterminatedBody(): Void {
		Assert.raises(() -> DeferredFixtureParsers.parse(':[A]\nunfinished'), ParseError);
	}

	@:pin('control')
	@:killer('M-DEFER-TRIGGER-REQUIRED')
	public function testDrainRequiresATriggerBeforeEofAndForAnEmptyQueue(): Void {
		final ctx: Parser = context('@[A]text');
		Assert.raises(() -> DeferredFixtureParsers.parseWith(ctx), ParseError);
		Assert.equals(4, ctx.maxFailPos);
		Assert.equals('deferred body trigger', ctx.maxFailExpected);
		Assert.raises(() -> DeferredFixtureParsers.parse(':'), ParseError);
	}

	@:pin('control')
	@:killer('M-DEFER-TRIGGER-EMPTY')
	public function testRuntimeRejectsAnEmptyTriggerMatch(): Void {
		final ctx: Parser = context('A');
		DeferredBodies.enqueue(ctx, { text: 'A' });
		Assert.raises(() -> DeferredBodies.drain(ctx, AnchoredRegex.of(''), AnchoredRegex.of('([A-Z]+)'), false), ParseError);
		Assert.equals(0, ctx.pos);
	}

	@:pin('control')
	@:killer('M-DEFER-RECORD-REQUIRED')
	public function testRuntimeRejectsUnmatchedAndEmptyRecordsWithoutAdvancing(): Void {
		final ctx: Parser = context('\nA');
		DeferredBodies.enqueue(ctx, { text: 'A' });
		final trigger: EReg = AnchoredRegex.of('\\n');
		Assert.raises(() -> DeferredBodies.drain(ctx, trigger, AnchoredRegex.of('(B)'), true), ParseError);
		Assert.raises(() -> DeferredBodies.drain(ctx, trigger, AnchoredRegex.of('()'), true), ParseError);
		Assert.equals(0, ctx.pos);
	}

	@:pin('control')
	@:killer('M-DEFER-FINISH')
	public function testGeneratedEntryRejectsADeclarationWithoutADrain(): Void {
		Assert.raises(() -> DeferredFixtureParsers.parse('^[A]!'), ParseError);
	}

	@:pin('control')
	@:killer('M-DEFER-CLEAN')
	public function testCleanRuntimeDrainClearsThePendingState(): Void {
		final ctx: Parser = context('\nA');
		DeferredBodies.enqueue(ctx, { text: 'A' });
		final batch: DeferredBatch = DeferredBodies.drain(ctx, AnchoredRegex.of('\\n'), AnchoredRegex.of('([A-Z]+)'), false);
		Assert.equals('A', batch.bodies[0].delimiter);
		Assert.isNull(ctx.deferred);
	}

	@:pin('control')
	@:killer('M-DEFER-MEMO-KEY')
	public function testMemoKeysIncludeDelimiterPolicyAndProvisionalErrors(): Void {
		final plain: Parser = context('\nunfinished');
		final indented: Parser = context('\nunfinished');
		DeferredBodies.enqueue(plain, { text: 'A' });
		DeferredBodies.enqueue(indented, { text: 'A', indentPattern: '\\t*' });
		Assert.notEquals(plain.memoKey('body'), indented.memoKey('body'));
		final continued: Parser = context('\nunfinished');
		DeferredBodies.enqueue(continued, { text: 'A', continuationPattern: '(.)\\n' });
		Assert.notEquals(plain.memoKey('body'), continued.memoKey('body'));

		final other: Parser = context('\nunfinished');
		DeferredBodies.enqueue(other, { text: 'B' });
		final trigger: EReg = AnchoredRegex.of('\\n');
		final record: EReg = AnchoredRegex.of('(.*)');
		for (ctx in [plain, indented, other]) Assert.equals(1, DeferredBodies.drain(ctx, trigger, record, true).bodies.length);
		Assert.equals(plain.memoKey('body'), indented.memoKey('body'));
		Assert.notEquals(plain.memoKey('body'), other.memoKey('body'));
	}

	@:pin('control')
	@:killer('M-DEFER-KEYWORD-ATOM')
	@:killer('M-DEFER-KEYWORD-ATOM-CORE')
	@:killer('M-DEFER-PROJECT-VALUE')
	@:killer('M-DEFER-PRATT-RECURSION')
	public function testKeywordOperandProjectsExactlyTheSelectedPrattValue(): Void {
		for (source => delimiter in [
			'&atom[A]!\nPOSTFIX\n' => 'POSTFIX',
			'&conditional[A]\nATOM\n' => 'ATOM',
			'&conditional?+?\nWHOLE\n' => 'WHOLE'
		]) switch DeferredFixtureParsers.parse(source) {
			case Keyword(line):
				final batch: DeferredBatch = line.batch;
				Assert.same([delimiter], batch.bodies.map(body -> body.delimiter));
				Assert.isTrue(batch.bodies[0].terminator != null);
			case _:
				Assert.fail('expected a keyword directive');
		}
	}

	@:pin('control')
	@:killer('M-DEFER-RECORD-REQUIRED')
	public function testSpanParserRejectsAnUnmatchedFinalFragment(): Void {
		final ctx: Parser = context('[END]\nunfinished');
		try {
			unit.macro.DeferredFixtureParsers.DeferredFixtureStrictSpanParser.parseWith(ctx);
			Assert.fail('expected an invalid deferred body record');
		} catch (exception: ParseError) {
			Assert.equals('expected a nonempty deferred body record', exception.message);
			Assert.equals(6, exception.span.from);
			Assert.equals(6, exception.span.to);
			Assert.equals(0, ctx.errors.length);
		}
	}

	@:pin('control')
	@:killer('M-DEFER-VALIDATE-MODE')
	@:killer('M-DEFER-APPLIES-ON-CHILDREN')
	@:killer('M-DEFER-VALIDATE-PROJECTION')
	@:killer('M-DEFER-VALIDATE-DRAIN')
	public function testDeferredMacroValidation(): Void {
		final mode: String = 'Deferred bodies require both declaration and drain rules in a text grammar';
		final place: String = 'Deferred body annotations belong on named grammar rules';
		final declaration: String = '@:defer expects one qualified static projection on a declaration rule';
		final drain: String = '@:drainDeferred expects a terminal and two patterns for the trigger and body records';
		Assert.same([
			'disabled',
			'enabled',
			mode,
			mode,
			mode,
			place,
			place,
			declaration,
			declaration,
			declaration,
			declaration,
			drain,
			drain,
			drain,
			drain,
			drain
		], DeferredFixtureValidation.diagnostics());
	}

	@:pin('control')
	@:killer('M-DEFER-EMPTY-CONTINUATION')
	public function testDrainRejectsAnEmptyContinuationBeforeReadingItsCapture(): Void {
		final ctx: Parser = context('\nA');
		DeferredBodies.enqueue(ctx, { text: 'A', continuationPattern: '(?=A)' });
		final trigger: EReg = AnchoredRegex.of('\\n');
		final record: EReg = AnchoredRegex.of('(A)');
		Assert.raises(DeferredBodies.drain.bind(ctx, trigger, record, true), ParseError);
		Assert.equals(0, ctx.pos);
	}

	@:pin('control')
	@:killer('M-DEFER-CONTINUATION-AT-EOF')
	public function testContinuationCanFinishALogicalRecordAtEof(): Void {
		final source: String = '\nA\\\n';
		final ctx: Parser = context(source);
		DeferredBodies.enqueue(ctx, { text: 'A', continuationPattern: '(A)\\\\\\n|($)' });
		final trigger: EReg = AnchoredRegex.of('\\n');
		final record: EReg = AnchoredRegex.of('([^\\n]*?)(?:\\n|$)');
		final batch = DeferredBodies.drain(ctx, trigger, record, false); // noqa: explicit-local-type
		final body = batch.bodies[0]; // noqa: explicit-local-type
		Assert.equals(1, batch.bodies.length);
		Assert.equals(1, body.body.from);
		Assert.equals(1, body.body.to);
		Assert.equals(1, body.terminator?.from);
		Assert.equals(source.length, body.terminator?.to);
		Assert.equals(source, batch.raw);
		Assert.equals(source.length, ctx.pos);
	}

	private static function fastBatch(value: DeferredFixtureRoot): DeferredBatch {
		return switch value {
			case Direct(line), Replay(line), OtherFallback(line): line.batch;
			case _: throw new haxe.Exception('expected the accepted batch');
		};
	}

	private static function context(source: String): Parser {
		return new Parser(new StringInput(source));
	}

}
