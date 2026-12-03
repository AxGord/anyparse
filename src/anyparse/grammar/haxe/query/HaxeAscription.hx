package anyparse.grammar.haxe.query;

import anyparse.check.Check.FixEdit;
import anyparse.query.Constructs;

/**
 * The one answer to "which edit ascribes a type the way a Haxe declaration does": a variable's, a parameter's and a
 * method's result type each stand behind a token of their own declaration, read off a probe the writer printed rather than
 * spelled, so a fix inserting an ascription writes it as the grammar does.
 */
@:nullSafety(Strict)
final class HaxeAscription {

	/**
	 * The edit at `at` ascribing `type` as the probe `text`, read back as `kind` to the one node `root`, ascribes the type at
	 * `typed` inside `own`: the text from the last token `own` carries before that type leads `type` in. Null when `own`
	 * carries no token there, or when `build` reads the probe with `type` in that type's place as no `kind`.
	 */
	public static function edit(
		build: Constructs, text: String, kind: ConstructKind, root: QueryNode, own: QueryNode, typed: Span, type: Built, at: Int
	): Null<FixEdit> {
		final base: Int = root.span?.from ?? -1;
		var lead: Int = -1;
		for (token in own.tokenSpans()) if (token.to <= typed.from) lead = token.from - base;
		final part: Span = new Span(typed.from - base, typed.to - base);
		return base < 0 || lead < 0 || build.substituted(text, new Span(0, text.length), part, type, kind) == null
			? null
			: { span: new Span(at, at), text: text.substring(lead, part.from) + type.text };
	}

}
