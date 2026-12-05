package anyparse.query;

using anyparse.util.Strings;

import anyparse.query.TokenSpans.TokenKind;
import anyparse.runtime.Span;

/** The parts of a find and of its replace that the two do not share, layout left out. */
typedef EditedParts = { final find: String; final replace: String; }

/** The rewritten module a carried find stands in: its tree and source, where the find starts, and the grammar that read them. */
typedef NewSpelling = {
	final tree: QueryNode;
	final source: String;
	final at: Int;
	final plugin: GrammarPlugin;
}

/**
 * The one answer to "what does an arm's replace change in its find, and does a re-spelled pair still change it the same way":
 * the edited parts of a pair, ends moved out of a name so a shared letter inside one is not a shared prefix, whether two
 * spellings differ only by layout, and whether a carried replace keeps what the rewrite put around the edit.
 */
@:nullSafety(Strict) final class ReplaceEdit {

	/** How much of the start a find and its replace share, the end of it never inside a name. */
	public static function prefixLength(find: String, replace: String): Int {
		var n: Int = MemberRegistryRename.sharedPrefix(find, replace);
		while (n > 0 && find.fastCodeAt(n - 1).isIdentChar() && (nameAt(find, n) || nameAt(replace, n))) n--;
		return n;
	}

	/** How much of the end a find and its replace share past their first `prefix` characters, the start of it never inside a name. */
	public static function suffixLength(find: String, replace: String, prefix: Int): Int {
		var n: Int = MemberRegistryRename.sharedSuffix(find, replace, prefix);
		while (n > 0 && nameAt(find, find.length - n) && (nameAt(find, find.length - n - 1) || nameAt(replace, replace.length - n - 1)))
			n--;
		return n;
	}

	/** Whether two spellings are one text once layout is left out. */
	public static function sameLayout(a: String, b: String): Bool {
		final blanks: EReg = ~/\s+/g;
		return blanks.replace(a, '') == blanks.replace(b, '');
	}

	/** What a find and its replace do not share at either end, layout left out. */
	public static function parts(find: String, replace: String): EditedParts {
		final prefix: Int = prefixLength(find, replace);
		final suffix: Int = suffixLength(find, replace, prefix);
		final blanks: EReg = ~/\s+/g;
		return {
			find: blanks.replace(find.substring(prefix, find.length - suffix), ''),
			replace: blanks.replace(replace.substring(prefix, replace.length - suffix), '')
		};
	}

	/**
	 * Whether a carried replace keeps what the rewrite added around the part of the find its edit changes. When the rewrite put
	 * text at an edge of that part (an argument ahead of it), the replace must carry the same text around its own middle: a
	 * replace that lost it still parses but cuts a call that no longer exists, so a candidate without it is passed over.
	 * A qualifier the rewrite put on the edited part (the operand of the field access the grammar reads there) belongs to the
	 * find's call: a replace that renames that call takes it, a replace that is another expression does not. A rewrite that
	 * changed the edited part itself leaves the question to the parser.
	 */
	public static function mirrors(find: String, replace: String, newFind: String, newReplace: String, spelling: NewSpelling): Bool {
		final was: EditedParts = parts(find, replace);
		final now: EditedParts = parts(newFind, newReplace);
		final at: Int = was.find.length == 0 ? -1 : now.find.indexOf(was.find);
		if (at < 0) return true;
		final tail: Int = at + was.find.length;
		// Text on both sides of the edited part is a group the rewrite put around it: whether the replace keeps it is the parser's call.
		if (at > 0 && tail < now.find.length) return true;
		final lead: String = now.find.substring(0, at);
		final qualifier: String = qualifierAt(newFind, newReplace, lead, spelling);
		final kept: String = qualifier != '' && lead.endsWith(qualifier) && !renames(find, replace, spelling.plugin)
			? lead.substring(0, lead.length - qualifier.length)
			: lead;
		return now.replace == kept + was.replace + now.find.substring(tail);
	}

	private static function nameAt(text: String, at: Int): Bool {
		return at >= 0 && at < text.length && text.fastCodeAt(at).isIdentChar();
	}

	/**
	 * The qualifier (`a.b.`, layout left out) of the field access the grammar reads where the new find's edited part starts, or an
	 * empty string: the operand chain of the FieldAccess node starting there whose field follows the text `lead` the rewrite put
	 * ahead of the edit (a member access on the edited call's result is a node starting there too, and is not that qualifier).
	 */
	private static function qualifierAt(newFind: String, newReplace: String, lead: String, spelling: NewSpelling): String {
		final kind: Null<String> = spelling.plugin.refShape().fieldAccessKind;
		if (kind == null) return '';
		var start: Int = spelling.at + prefixLength(newFind, newReplace);
		while (start < spelling.source.length && SourceText.isSpace(spelling.source.fastCodeAt(start))) start++;
		for (node in TreePath.ancestorsAt(spelling.tree, start)) {
			final span: Null<Span> = node.span;
			if (span == null) continue;
			if (node.kind != kind || span.from != start) continue;
			final qualifier: String = ~/\s+/g.replace(spelling.source.substring(start, span.to - (node.name ?? '').length), '');
			if (qualifier != '' && lead.endsWith(qualifier)) return qualifier;
		}
		return '';
	}

	/** Whether each edited part of a find and its replace is one word of the grammar, so the edit swaps one name for another. */
	private static function renames(find: String, replace: String, plugin: GrammarPlugin): Bool {
		final prefix: Int = prefixLength(find, replace);
		final suffix: Int = suffixLength(find, replace, prefix);
		return isOneWord(find.substring(prefix, find.length - suffix), plugin)
			&& isOneWord(replace.substring(prefix, replace.length - suffix), plugin);
	}

	private static function isOneWord(text: String, plugin: GrammarPlugin): Bool {
		return plugin.tokenSpans(text, 0, text.length).filter(token -> token.kind == TokenKind.Word).length == 1;
	}

}
