package anyparse.format;

import anyparse.core.Doc;
import anyparse.core.DocMeasure;

using Lambda;
using StringTools;

/**
 * What the doc-comment rules say about ONE member gap, read from the two members' leading comments and the
 * `afterFieldsWithDocComments` / `beforeDocCommentEmptyLines` policies (`MemberGap.docGap`).
 */
enum abstract DocGapVerdict(Int) {

	/** No doc-comment rule touches the gap: the source blank and the other rules decide. */
	final Keep = 0;

	/** A `One` policy adds a blank line (after a doc-led member, or before one). */
	final Blank = 1;

	/** The after-doc `None` policy drops the SOURCE blank; another rule may still add one. */
	final StripsSource = 2;

	/** The before-doc `None` policy forces the gap to zero blanks and vetoes every adding rule. */
	final NoBlank = 3;

}

/** A type body member as the doc-comment rule reads it: the comments in front of it, in source order. */
typedef LeadingCommented = { var leadingComments: Array<String>; }

/**
 * The blank-line policy a writer applies to the gap BETWEEN two adjacent members of a type body, as the runtime
 * predicates both sides read: the macro-generated writer splices calls to `docLed` / `docStrips` / `docVetoes` /
 * `docAdds` (`TriviaBlockLowering`) and to `multiline` (`WriterBlankLowering.blankAroundMultilineExprs`), and the
 * `member-order` check reaches the same functions through `GrammarPlugin.memberGapPolicy`, so the blank lines the
 * check demands are the ones `fmt` writes.
 *
 * Two rules live here. The doc-comment rule: a member whose leading comments carry a doc comment gets a blank line
 * after it (`afterFieldsWithDocComments`) and before it (`beforeDocCommentEmptyLines`) under `One`, none under `None`
 * - and the before-policy is the last write to the gap, so its `None` wins over every adding rule. The multi-line
 * rule (`aroundMultilineFields`): a gap next to a member whose rendered Doc breaks over several lines gets that many
 * blank lines when nothing else put one there; it is measured on the Doc, so it runs after every source-driven rule
 * and is not vetoed by them. The Doc is measured because a member's multi-line-ness cannot be told from its shape
 * (`final a = ['x'];` fits and a twenty-element one does not), unlike a type's, which `betweenSingleLineTypes` resolves
 * structurally at macro time.
 */
@:nullSafety(Strict) final class MemberGap {

	/** The opening of a doc comment - the leading-comment prefix the doc-comment rule keys on. */
	private static final DOC_OPEN: String = '/**';

	/** The opening of a line comment. */
	private static final LINE_OPEN: String = '//';

	/**
	 * Whether the doc-comment rule drops the gap's SOURCE blank: after a
	 * doc-led member under `after = None`, or before one under `before = None`.
	 */
	public static inline function docStrips(
		prevDocLed: Bool, nextDocLed: Bool, after: CommentEmptyLinesPolicy, before: CommentEmptyLinesPolicy
	): Bool {
		return (prevDocLed && after == None) || (nextDocLed && before == None);
	}

	/** Whether the before-doc `None` policy vetoes every rule that would ADD a blank to the gap - it is the gap's last write. */
	public static inline function docVetoes(nextDocLed: Bool, before: CommentEmptyLinesPolicy): Bool {
		return nextDocLed && before == None;
	}

	/** Whether the doc-comment rule adds a blank line: after a doc-led member under `after = One`, or before one under `before = One`. */
	public static inline function docAdds(
		prevDocLed: Bool, nextDocLed: Bool, after: CommentEmptyLinesPolicy, before: CommentEmptyLinesPolicy
	): Bool {
		return (prevDocLed && after == One) || (nextDocLed && before == One);
	}

	/**
	 * The blank lines at one edge of a type body — between its `{` and the first member, or the last member (or the
	 * orphan comments after it) and its `}`: a `stated` count is exact whatever the source holds there; `null` (the config
	 * said nothing) keeps the one source blank `sourceBlank` reports when `policy` is `Keep`.
	 */
	public static inline function bodyEdge(stated: Null<Int>, policy: KeepEmptyLinesPolicy, sourceBlank: Bool): Int {
		return stated ?? (policy == Keep && sourceBlank ? 1 : 0);
	}

	/** The verdict on a gap once the heading rule joins the doc-comment one (`doc`): a heading's blank yields only to the doc veto. */
	public static inline function headedGap(doc: DocGapVerdict, headingAdds: Bool): DocGapVerdict {
		return headingAdds && doc != NoBlank ? Blank : doc;
	}

	/**
	 * Whether a member is glued into the subgroup a line-comment heading opened, so no counted between-members blank
	 * (`betweenVars`, `betweenFunctions`, an enum's `betweenFields`) splits it: the previous member heads or continues the
	 * group (`inGroup`), the source holds no blank line between them, and the member is of the previous one's kind and
	 * carries neither a comment of its own nor a doc-led mark. A blank the author wrote ends the group and stays.
	 */
	public static inline function groupGlued(
		inGroup: Bool, sourceBlank: Bool, leadingComments: Array<String>, docLed: Bool, sameKind: Bool
	): Bool {
		return inGroup && !sourceBlank && leadingComments.length == 0 && !docLed && sameKind;
	}

	/**
	 * The `stated` count of a type body edge (`bodyEdge`'s first argument) once the body's doc comments are read:
	 * `ifDoc`, the kind's `…TypeIfDocComments` count, replaces it when the body holds a doc comment (`bodyHasDoc`);
	 * `null` there leaves `stated`, and the body is then not scanned. `alsoDoc` is a body the caller already knows holds a
	 * member that counts as doc-led for another reason (its metadata, under `@:fmt(metadataCountsAsDoc(...))`).
	 */
	public static function docEdge<T: LeadingCommented>(
		stated: Null<Int>, ifDoc: Null<Int>, members: Array<T>, trailing: Array<String>, alsoDoc: Bool = false
	): Null<Int> {
		return ifDoc != null && (alsoDoc || bodyHasDoc(members, trailing)) ? ifDoc : stated;
	}

	/**
	 * Whether a type body holds a doc comment among its direct children: in front of one of its `members` or among the
	 * `trailing` comments before its `}`. A body with no member holds comments only and has no member a doc documents,
	 * so it answers false; a doc inside a member's own body or a conditional branch is not the body's.
	 */
	public static function bodyHasDoc<T: LeadingCommented>(members: Array<T>, trailing: Array<String>): Bool {
		return members.length > 0 && (docLed(trailing) || members.exists(m -> docLed(m.leadingComments)));
	}

	/** Whether a member's leading comments carry a doc comment (`/**`), which is what the doc-comment rule keys on. */
	public static function docLed(leadingComments: Array<String>): Bool {
		return leadingComments.exists(c -> c.startsWith(DOC_OPEN));
	}

	/** Whether a member's leading comments carry a line comment (`//`), the kind that labels a group of members. */
	public static function lineCommentLed(leadingComments: Array<String>): Bool {
		return leadingComments.exists(c -> c.startsWith(LINE_OPEN));
	}

	/**
	 * Whether a member's leading comments are a run of line comments (`//`) and nothing else: a heading over a group
	 * of members, which no doc-comment rule owns.
	 */
	public static function lineCommentRun(leadingComments: Array<String>): Bool {
		return leadingComments.length > 0 && !leadingComments.exists(c -> !c.startsWith(LINE_OPEN));
	}

	/** Whether a member takes the blank line a heading asks for: `count` is above 0 and a `lineCommentRun` leads the member. */
	public static function headingAdds(count: Int, leadingComments: Array<String>): Bool {
		return count > 0 && lineCommentRun(leadingComments);
	}

	/**
	 * Whether the group stays open after a member under `glue` (the `glueCommentedGroups` knob): the member heads one
	 * (a `lineCommentRun` leads it) or is glued into one (`glued`, `groupGlued`'s answer).
	 */
	public static function groupOpenAfter(glue: Bool, leadingComments: Array<String>, glued: Bool): Bool {
		return glue && (glued || lineCommentRun(leadingComments));
	}

	/**
	 * Whether a member's leading comments end in a doc comment directly after a line comment (`/** a *\/ // b /** c *\/`).
	 * The before-doc blank of such a member belongs inside the cluster, in front of that last doc, so `docAdds` must
	 * not also put one in the gap above it; the other rules on that gap still apply.
	 */
	public static function docSplitLead(leadingComments: Array<String>): Bool {
		var last: Int = leadingComments.length - 1;
		while (last >= 0 && !leadingComments[last].startsWith(DOC_OPEN)) last--;
		return last > 0 && leadingComments[last - 1].startsWith('//');
	}

	/** The doc-comment rule's whole verdict on one gap, composed from `docVetoes`, `docAdds` and `docStrips` in the writer's precedence. */
	public static function docGap(
		prevDocLed: Bool, nextDocLed: Bool, after: CommentEmptyLinesPolicy, before: CommentEmptyLinesPolicy, nextSplitLead: Bool
	): DocGapVerdict {
		return if (docVetoes(nextDocLed, before))
			NoBlank
		else if (docAdds(prevDocLed, nextDocLed && !nextSplitLead, after, before))
			Blank
		else if (docStrips(prevDocLed, nextDocLed, after, before))
			StripsSource
		else
			Keep;
	}

	/**
	 * Whether the member Doc `d` renders over several lines: it carries a forced break, or its flat width plus ONE
	 * indent level overflows the line. Two widths are read, as each is blind to what the other counts: `flatTokenWidth` takes
	 * a `BodyGroup` (a function body `functionBody: fitLine` may move to its own line) for zero, and the walk that counts it
	 * stops at an `OptHardline`. One level is exact for a top-level type and under-counts for a nested one, which can only
	 * cost a blank a stricter measure would have added - never a spurious one.
	 */
	public static function multiline(d: Doc, opt: WriteOptions): Bool {
		final cols: Int = opt.indentChar == IndentChar.Space ? opt.indentSize : opt.tabWidth;
		return DocMeasure.hasForcedBreak(d)
			|| cols + DocMeasure.flatTokenWidth(d) > opt.lineWidth
			|| cols + DocMeasure.flatFirstLineWidthThroughBodyGroup(d) > opt.lineWidth;
	}

	/**
	 * Whether the member Doc `d` renders on one line, by the `multiline` measure; false for no member. The test a gap
	 * between two functions reads for `betweenSingleLineFunctions`.
	 */
	public static function singleLine(d: Null<Doc>, opt: WriteOptions): Bool {
		return d != null && !multiline(d, opt);
	}

	/**
	 * The blank lines the writer FORCES into a member gap, whatever the source holds there, or null when it leaves the
	 * gap to the source and the other rules: `doc` is the doc-comment verdict (`docGap`), `multilineNeighbour` whether
	 * either member renders over several lines (`multiline`), `aroundMultiline` the `aroundMultilineFields` knob. The
	 * composition of the writer's two steps: the doc-comment rule writes its blank (`Blank`) or forces zero (`NoBlank`),
	 * and only then does the multi-line rule top an EMPTY gap up to the knob - so it lifts a forced zero too, while a
	 * gap that already holds the doc blank keeps that one. A positive answer is a MINIMUM: the writer fills an EMPTY
	 * gap with that many blank lines and keeps a non-empty one as the source has it (up to `maxAnywhereInFile`); 0
	 * is exact. `StripsSource` answers null: whether the gap ends up blank depends on rules outside this policy.
	 */
	public static function forcedBlanks(doc: DocGapVerdict, multilineNeighbour: Bool, aroundMultiline: Int): Null<Int> {
		return if (doc == Blank)
			1
		else if (multilineNeighbour && aroundMultiline > 0)
			aroundMultiline
		else if (doc == NoBlank)
			0
		else
			null;
	}

	/** The blank count a gap takes from `@:fmt(gapRule(...))`: `count` when either side of it runs over several lines. */
	public static function aroundMultiline(elem: Doc, prior: Null<Doc>, count: Int, opt: WriteOptions): Int {
		return count > 0 && (multiline(elem, opt) || (prior != null && multiline(prior, opt))) ? count : 0;
	}

}
