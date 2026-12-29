package anyparse.format;

import anyparse.core.D;
import anyparse.core.Doc;
import anyparse.core.LeafTag;
import anyparse.format.wrap.LineCommentPastSep;

using StringTools;

/** Result of one step of the walk that looks for a body's opening brace. */
private enum OpenScan {

	/** The brace was found and `doc` is the subtree with the comment after it. */
	Placed(doc: Doc);

	/** Nothing refuses yet; `opened` once the brace has been passed. */
	Scanning(opened: Bool);

	/** The body does not open with a brace on the head's line, or the place after that brace is not free. */
	Refused;

}

/** What the end of a construct's head is, read from the right. */
private enum HeadTail {

	/** The head ends in the line comment `comment`; `kept` is the head without it. */
	Commented(kept: Doc, comment: Doc);

	/** Nothing visible here: the end is further left. */
	Blank;

	/** The head ends in something else. */
	Other;

}

/**
 * The one answer to "where does a line comment that closes a construct's head sit relative to the brace that opens its
 * body": after the brace, so `if (a) // c` + `{` is written `if (a) { // c`, under `lineEnds.leftCurlyBeforeHeadComment`.
 *
 * The answer is read from the Doc the body is already written as, so it holds what the brace policies and the
 * single-statement brace verdict decided: a body whose brace starts its own line, or that lost its braces, has no brace
 * on the head's line and is refused. So are a brace already followed by a comment, a block comment and a run of several
 * comments. A refusal leaves the layout as it was, the comment where the source put it.
 */
@:nullSafety(Strict) final class HeadCommentIntoBody {

	/**
	 * `body` with `comment` after its opening brace, or null when `comment` is not one lone line comment or `body` offers
	 * no such place. `body` may start with the separator before the brace. An empty `{}` opens onto two lines, as it does
	 * with the comment written inside it.
	 */
	public static function insert(comment: Doc, body: Doc): Null<Doc> {
		return switch comment {
			case Text(_, _, LineComment):
				switch scan(body, comment, false) {
					case Placed(doc): doc;
					case Scanning(_), Refused: null;
				}
			case _: null;
		};
	}

	/** `head` then `body`, the line comment that closes `head` moved after the brace that opens `body` where there is a place for it. */
	public static function join(head: Doc, body: Doc): Doc {
		final moved: Null<Doc> = switch tailOf(head) {
			case Commented(kept, comment) if (!endsInComment(kept)):
				final placed: Null<Doc> = insert(comment, body);
				placed == null ? null : Concat([kept, placed]);
			case _: null;
		};
		return moved ?? Concat([head, body]);
	}

	private static inline function rewrap(scanned: OpenScan, wrap: (Doc) -> Doc): OpenScan {
		return switch scanned {
			case Placed(doc): Placed(wrap(doc));
			case Scanning(_), Refused: scanned;
		};
	}

	private static inline function rewrapTail(tail: HeadTail, wrap: (Doc) -> Doc): HeadTail {
		return switch tail {
			case Commented(kept, comment): Commented(wrap(kept), comment);
			case Blank, Other: tail;
		};
	}

	/** One step of the walk to the body's opening brace and the break after it; a Doc it does not name is refused. */
	private static function scan(d: Doc, comment: Doc, opened: Bool): OpenScan {
		return switch d {
			case Empty, OptSpace(_), OptSpaceSkipAfterHardline: Scanning(opened);
			case Text(s, _, tag): scanText(s, tag, comment, opened);
			case Line(flat): opened && D.isHardline(flat) ? Placed(Concat([comment, d])) : Refused;
			case Concat(items): scanItems(items, comment, opened);
			case Nest(indent, inner): rewrap(scan(inner, comment, opened), x -> Nest(indent, x));
			case Group(inner): rewrap(scan(inner, comment, opened), x -> Group(x));
			case BodyGroup(inner): rewrap(scan(inner, comment, opened), x -> BodyGroup(x));
			case WrapBoundary(inner): rewrap(scan(inner, comment, opened), x -> WrapBoundary(x));
			case _: Refused;
		};
	}

	/** The leaf step of `scan`: a blank before the brace, the brace itself, or an empty `{}`. */
	private static function scanText(s: String, tag: Null<LeafTag>, comment: Doc, opened: Bool): OpenScan {
		if (opened) return Refused;
		if (s.trim().length == 0) return Scanning(false);
		if (s.fastCodeAt(0) != '{'.code) return Refused;
		return switch tag {
			case Delimiter(Collection, Opens): Scanning(true);
			case Delimiter(EmptyCollection, _):
				final close: Doc = DelimiterLeaf.leaf(s.substr(s.length - 1));
				Placed(Concat([DelimiterLeaf.leaf(s.charAt(0)), comment, D.hardline(), close]));
			case _: Refused;
		};
	}

	/** Walks `items` left to right, carrying across siblings whether the brace was passed. */
	private static function scanItems(items: Array<Doc>, comment: Doc, opened: Bool): OpenScan {
		var passed: Bool = opened;
		for (i in 0...items.length) switch scan(items[i], comment, passed) {
			case Placed(doc):
				final out: Array<Doc> = items.copy();
				out[i] = doc;
				return Placed(Concat(out));
			case Scanning(next):
				passed = next;
			case Refused:
				return Refused;
		}
		return Scanning(passed);
	}

	/** What `d` ends in; only containers that render their content unconditionally are entered. */
	private static function tailOf(d: Doc): HeadTail {
		return switch d {
			case Empty: Blank;
			case Concat([comment, _]) if (LineCommentPastSep.isGuardedLineComment(d)): Commented(Empty, comment);
			case Concat(items): tailOfItems(items);
			case Nest(indent, inner): rewrapTail(tailOf(inner), x -> Nest(indent, x));
			case Group(inner): rewrapTail(tailOf(inner), x -> Group(x));
			case BodyGroup(inner): rewrapTail(tailOf(inner), x -> BodyGroup(x));
			case WrapBoundary(inner): rewrapTail(tailOf(inner), x -> WrapBoundary(x));
			case _: Other;
		};
	}

	private static function tailOfItems(items: Array<Doc>): HeadTail {
		var i: Int = items.length;
		while (--i >= 0) switch tailOf(items[i]) {
			case Commented(kept, comment):
				final out: Array<Doc> = items.slice(0, i);
				out.push(kept);
				return Commented(Concat(out), comment);
			case Other:
				return Other;
			case Blank:
		}
		return Blank;
	}

	/**
	 * Whether `d` ends in a comment, or in the line break a line comment forces: the comment after it is one of a run.
	 */
	private static function endsInComment(d: Doc): Bool {
		return switch d {
			case Line(flat): D.isHardline(flat);
			case OptHardlineSkipBeforeHardline: true;
			case Text(_, _, tag): DelimiterLeaf.isComment(tag);
			case Nest(_, inner), Group(inner), BodyGroup(inner), WrapBoundary(inner): endsInComment(inner);
			case Concat(items):
				var i: Int = items.length - 1;
				while (i >= 0 && tailOf(items[i]).match(Blank)) i--;
				i >= 0 && endsInComment(items[i]);
			case _: false;
		};
	}

}
