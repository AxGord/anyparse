package anyparse.runtime;

/**
 * The delimiter value projected from a parsed declaration.
 * An optional continuation pattern consumes a continued record fragment and captures its retained text in group one.
 * The optional indentation prefix is ignored after the fragments have been joined for comparison.
 */
typedef DeferredDelimiter = { final text: String; final ?indentPattern: String; final ?continuationPattern: String; }

/** The original input ranges of one body and its closing record. */
typedef DeferredBody = { final delimiter: String; final body: Span; final terminator: Null<Span>; }

/** A drain's original text and ordered body ranges. Its span includes the trigger and closing records. */
typedef DeferredBatch = { final raw: String; final span: Span; final bodies: Array<DeferredBody>; }

private typedef DeferredRequest = { final delimiter: DeferredDelimiter; final previous: Null<DeferredRequest>; }

/** A persistent parser checkpoint. Only publishing a completed parse exposes its diagnostics. */
typedef DeferredState = { final last: Null<DeferredRequest>; final errors: Array<ParseError>; }

/** Runtime support for generated deferred-record rules. The grammar supplies the record syntax. */
@:nullSafety(Strict) final class DeferredBodies {

	/** Queue a declaration after its grammar rule returns successfully. */
	public static function enqueue(ctx: Parser, delimiter: DeferredDelimiter): Void {
		final state: Null<DeferredState> = ctx.deferred;
		ctx.deferred = { last: { delimiter: delimiter, previous: state?.last }, errors: state?.errors ?? [] };
	}

	/** Consume a trigger and one body per queued declaration, including each closing record. */
	public static function drain(ctx: Parser, trigger: EReg, record: EReg, tolerant: Bool): DeferredBatch {
		final start: Int = ctx.pos;
		final input: Input = ctx.input;
		final state: Null<DeferredState> = ctx.deferred;
		var cursor: Int = start;
		if (input.matchAt(trigger, start)) {
			final width: Int = trigger.matched(0).length;
			if (width == 0) throw new ParseError(new Span(start, start), 'expected a nonempty deferred body trigger');
			cursor += width;
		} else if (start != input.length || state?.last == null) {
			ctx.recordFail(start, 'deferred body trigger');
			throw ParseError.backtrack;
		}

		final bodies: Array<DeferredBody> = [];
		final errors: Array<ParseError> = state?.errors.copy() ?? [];
		for (delimiter in inOrder(state?.last)) {
			final body: DeferredBody = readBody(input, cursor, delimiter, record);
			bodies.push(body);
			final terminator: Null<Span> = body.terminator;
			if (terminator != null) {
				cursor = terminator.to;
			} else {
				final error: ParseError = new ParseError(body.body, 'unterminated deferred body', delimiter.text);
				if (!tolerant) throw error;
				errors.push(error);
				cursor = body.body.to;
			}
		}

		ctx.pos = cursor;
		ctx.deferred = errors.length == 0 ? null : { last: null, errors: errors };
		return { raw: input.substring(start, cursor), span: new Span(start, cursor), bodies: bodies };
	}

	/** Publish diagnostics only after the generated entry has accepted the input. */
	public static function finish(ctx: Parser): Void {
		final state: Null<DeferredState> = ctx.deferred;
		if (state == null) return;
		if (state.last != null) throw new ParseError(new Span(ctx.pos, ctx.pos), 'undrained deferred body', state.last.delimiter.text);
		for (error in state.errors) ctx.errors.push(error);
		ctx.deferred = null;
	}

	/** Encode the ordered declarations and uncommitted diagnostics without ambiguity between values. */
	public static function memoKey(state: DeferredState): String {
		final pending: Array<String> = inOrder(state.last)
			.map(delimiter -> '${memoText(delimiter.text)}${memoText(delimiter.indentPattern)}${memoText(delimiter.continuationPattern)}');
		final errors: Array<String> = state.errors.map(error -> '${error.span.from}:${error.span.to}:${memoText(error.expected)}');
		return '|d${pending.join('')}|e${errors.join('')}';
	}

	private static inline function memoText(text: Null<String>): String {
		final value: String = text ?? '';
		return '${value.length}:$value';
	}

	private static function inOrder(last: Null<DeferredRequest>): Array<DeferredDelimiter> {
		final pending: Array<DeferredDelimiter> = [];
		var request: Null<DeferredRequest> = last;
		while (request != null) {
			pending.push(request.delimiter);
			request = request.previous;
		}
		pending.reverse();
		return pending;
	}

	/**
	 * Tolerant EOF recovery requires record coverage through the last input character.
	 * An unmatched or empty record is malformed input in every parser mode.
	 */
	private static function readBody(input: Input, start: Int, delimiter: DeferredDelimiter, record: EReg): DeferredBody {
		final pattern: Null<String> = delimiter.indentPattern;
		final indent: Null<EReg> = pattern == null ? null : AnchoredRegex.of(pattern);
		final continuationPattern: Null<String> = delimiter.continuationPattern;
		final continuation: Null<EReg> = continuationPattern == null ? null : AnchoredRegex.of(continuationPattern);
		var cursor: Int = start;
		while (cursor < input.length) {
			final recordStart: Int = cursor;
			var joined: Null<StringBuf> = null;
			while (cursor < input.length && continuation != null && input.matchAt(continuation, cursor)) {
				final width: Int = continuation.matched(0).length;
				if (width == 0) throw new ParseError(new Span(cursor, cursor), 'expected a nonempty deferred body continuation');
				if (joined == null) joined = new StringBuf();
				joined.add(continuation.matched(1));
				cursor += width;
			}
			var text: String = '';
			if (cursor < input.length) {
				if (!input.matchAt(record, cursor) || record.matched(0).length == 0)
					throw new ParseError(new Span(cursor, cursor), 'expected a nonempty deferred body record');
				text = record.matched(1);
				cursor += record.matched(0).length;
			}
			if (joined != null) {
				joined.add(text);
				text = joined.toString();
			}
			final prefix: Int = indent != null && AnchoredRegex.matchIn(indent, text, 0) ? indent.matched(0).length : 0;
			if (text.substr(prefix) == delimiter.text)
				return { delimiter: delimiter.text, body: new Span(start, recordStart), terminator: new Span(recordStart, cursor) };
		}
		return { delimiter: delimiter.text, body: new Span(start, cursor), terminator: null };
	}

}
