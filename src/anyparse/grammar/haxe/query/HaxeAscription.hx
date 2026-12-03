package anyparse.grammar.haxe.query;

import anyparse.check.Check.FixEdit;
import anyparse.query.Constructs;

/**
 * The one answer to "which edit ascribes a type the way a Haxe declaration does": a variable's, a parameter's and a
 * method's result type each stand behind a token of their own declaration, read off a probe the writer printed rather than
 * spelled, so a fix inserting an ascription writes it as the grammar does. A variable's initial value and a parameter's
 * default value are led in the same way.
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

	/**
	 * The edit at `at` giving `value`, an expression, as the value `own` holds as its last part in the member probe `text`
	 * read back to `root`: the text from the end of the part ahead of the token leading that value in, so the gap the writer
	 * leaves before the token comes along. Null when `own` carries no such token, or when `build` reads the probe with `value`
	 * in its value's place as no member.
	 */
	public static function valued(build: Constructs, text: String, root: QueryNode, own: QueryNode, value: Built, at: Int): Null<FixEdit> {
		final base: Int = root.span?.from ?? -1;
		final held: Null<Span> = own.children.length == 0 ? null : own.children[own.children.length - 1].span;
		if (base < 0 || held == null || value.kind != Expression) return null;
		final tokens: Array<Span> = own.tokenSpans();
		var lead: Int = -1;
		for (token in tokens) if (token.to <= held.from) lead = token.from;
		// The gap opens where the last token, part or type ahead of the leading token ends.
		final ahead: Array<Null<Span>> = own.children.map(child -> child.span);
		ahead.push(own.type?.span);
		for (token in tokens) ahead.push(token);
		var gap: Int = -1;
		for (span in ahead) if (span != null && span.to <= lead && span.to > gap) gap = span.to;
		final part: Span = new Span(held.from - base, held.to - base);
		return lead < 0 || gap < 0 || build.substituted(text, new Span(0, text.length), part, value, Member) == null
			? null
			: { span: new Span(at, at), text: text.substring(gap - base, part.from) + value.text };
	}

}
