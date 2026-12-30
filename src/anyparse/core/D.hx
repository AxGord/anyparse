package anyparse.core;

using StringTools;

/**
 * Builder helpers for `Doc`.
 *
 * Kept as a short `D` class so that grammar writers can write
 * `D.group(D.concat([D.text("["), ...]))` without ceremony. All helpers
 * are `inline`, so at the call site they compile into direct `Doc`
 * constructor applications — no runtime cost.
 */
@:nullSafety(Strict) class D {

	/**
	 * The width of an arrow-body marker (`IfResidualLineExceeds`) that a line comment after `->` has decided: every line
	 * exceeds it, so the body takes the break side, and no probe keeps that body on the `->` line.
	 */
	public static inline final DECIDED_ARROW_BREAK: Int = 0;

	/** Nothing. */
	public static inline function empty(): Doc return Empty;

	/** Literal string with no line breaks. */
	public static inline function text(s: String): Doc return Text(s);

	/** A potential break. In flat mode becomes a single space. */
	public static inline function line(): Doc return Line(' ');

	/** A potential break. In flat mode collapses to nothing. */
	public static inline function softline(): Doc return Line('');

	/** A mandatory break. Always forces a newline, even in flat mode. */
	public static inline function hardline(): Doc return Line('\n');

	/**
	 * Whether the flat text of a `Line` is `hardline`'s: the one answer to "is this Line a mandatory break". Every reader of a
	 * `Line(flat)` asks it here rather than testing the encoding itself.
	 */
	public static inline function isHardline(flat: String): Bool return flat.length > 0 && flat.fastCodeAt(0) == '\n'.code;

	/** Adds `n` columns of indentation to breaks inside `inner`. */
	public static inline function nest(n: Int, inner: Doc): Doc return Nest(n, inner);

	/** Wraps `inner` as a unit that the renderer will try to flatten. */
	public static inline function group(inner: Doc): Doc return Group(inner);

	/**
	 * omega-group-rest-probe: `group`, or its rest-aware twin `GroupWithRestProbe` when
	 * `restAware`. A plain `Group` decides its fit on `col + flatWidth` alone, blind
	 * to what follows on the same physical line (a statement `;`, an enclosing `)`,
	 * the space after `=`); the twin subtracts that rest from the budget at render
	 * time, matching the fork's `lengthAfter` bias. The one spelling of that choice:
	 * `WrapList`'s `@:fmt(groupRestProbe)` Stars and `BinaryChainEmit`'s rest-aware
	 * chains both build through it.
	 */
	public static inline function groupOrRestProbe(inner: Doc, restAware: Bool): Doc
		return restAware ? GroupWithRestProbe(inner) : Group(inner);

	/** Concatenates several docs in order. */
	public static inline function concat(items: Array<Doc>): Doc return Concat(items);

	/**
	 * Wadler `fillSep`. Packs `items` left-to-right joined by `sep`, breaking
	 * before any item that would overflow the current line. The `sep`'s
	 * `Line` becomes a hardline at the Fill's indent on overflow, and stays
	 * flat between items that fit.
	 */
	public static inline function fill(items: Array<Doc>, sep: Doc): Doc return Fill(items, sep);

	/**
	 * Optional inline whitespace, dropped when immediately followed by a
	 * break-mode `Line`. Used for lead trailing spaces that must vanish
	 * before a hardline (e.g. `leftCurly=Next`).
	 */
	public static inline function optSpace(s: String): Doc return OptSpace(s);

	/**
	 * Inline single space that drops when the last emitted output
	 * was a hardline. See `Doc.OptSpaceSkipAfterHardline` for the
	 * trade-off vs `OptSpace`.
	 */
	public static inline function optSpaceSkipAfterHardline(): Doc return OptSpaceSkipAfterHardline;

	/**
	 * Whether `d` is a leaf, a node with no `Doc` child: the one answer to "is this Doc node a leaf". A walk that looks
	 * for a node kind can return a leaf as it is without a memo entry, and leaves are most of a Doc's nodes.
	 */
	public static inline function isLeaf(d: Doc): Bool {
		return switch d {
			case Empty, Text(_), Line(_), OptSpace(_), OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline,
				OptSpaceSkipAfterHardline:
				true;
			case _: false;
		};
	}

	/** Places `sep` between each item of `items`. Returns a fresh array. */
	public static function intersperse(items: Array<Doc>, sep: Doc): Array<Doc> {
		if (items.length <= 1) return items.copy();
		final result: Array<Doc> = [];
		for (i in 0...items.length) {
			if (i > 0) result.push(sep);
			result.push(items[i]);
		}
		return result;
	}

	/**
	 * A run of items that packs when the line cannot hold it and stays a
	 * plain space-joined `Concat` when it can — `IfLineExceeds(threshold,
	 * Fill(items, Line(' ')), Concat(items joined by ' '))`, over the items
	 * that carry output. An `Empty` item is dropped rather than kept: a fill
	 * puts its separator between EVERY adjacent pair, so an `Empty` left in
	 * the list spends one on nothing and doubles the space (or the break) at
	 * that seam.
	 *
	 * WHY THE GLUED SIDE EXISTS AT ALL, given that a `Fill` whose items fit
	 * renders exactly the same bytes. Because a `Fill` does not MEASURE the
	 * same. Several probes walk a doc with the frame in `MBreak` and read a
	 * `Line` as a committed break — `Renderer.naturalFirstLineGluable` is the
	 * one that bites: it aborts the natural first line at the fill's first
	 * separator, so `WrapList.emitCondition` concludes the condition breaks
	 * and opens `if (` / `)` onto their own lines around a condition that fit
	 * on one, on conditions that fit well inside the limit. Those walkers
	 * descend the FLAT side of an `If*` probe, so gating the fill behind one
	 * hands every measurement the glued shape it saw before and keeps the fill
	 * for the case it was built for.
	 *
	 * `threshold` is the caller's line budget in the `>= n` convention the
	 * `If*Exceeds` family uses (pass `lineWidth + 1` to break on a strict
	 * overflow, so a run landing exactly on the limit stays glued).
	 */
	public static function fillOnOverflow(items: Array<Doc>, threshold: Int): Doc {
		final kept: Array<Doc> = [
			for (item in items)
				switch item {
					case Empty: continue;
					case _: item;
				}
		];
		return switch kept.length {
			case 0: Empty;
			case 1: kept[0];
			case _: IfLineExceeds(threshold, Fill(kept, Line(' ')), Concat(intersperse(kept, Text(' '))));
		};
	}

	/**
	 * Wadler-style `flatten`: structurally rewrites `d` into a Doc that
	 * renders as if the renderer were forced into MFlat mode for every
	 * Group / IfBreak / threshold-conditional. Unconditional hardlines
	 * (`Line("\n")`) collapse to `Empty` since their flat output `"\n"`
	 * would still break. Optional whitespace primitives (`OptSpace`,
	 * `OptHardline`, `OptHardlineSkipAtOpenDelim`,
	 * `OptHardlineSkipBeforeHardline`) reduce to their
	 * no-break inline form (`Text(s)` or `Empty`). `Nest` indent is
	 * dropped — irrelevant in flat mode.
	 *
	 * Used by writer-side overrides that force inline collapse of a
	 * body sub-tree regardless of width — e.g. fork's
	 * `expressionIfWithBlocks` knob collapses an if-expression's block
	 * body to a single line.
	 *
	 * Caveat: the transform is line-oriented, not syntax-aware. Inputs
	 * containing `// line comments` (Trivia mode) collapse the comment
	 * marker against the next token and break syntax. Caller is
	 * responsible for guarding against such inputs (or accepting the
	 * limitation, mirroring fork's behaviour).
	 */
	public static function flatten(d: Doc): Doc {
		final conditional: Null<Doc> = flattenConditional(d);
		if (conditional != null) return conditional;
		return switch d {
			case Empty: Empty;
			case Text(_): d;
			case Line(flat): flat == '\n' ? Empty : Text(flat);
			case Nest(_, inner), BreakCommit(_, inner), LeadingBreak(_, inner), BreakMark(inner, _): flatten(inner);
			case Group(inner), GroupWithRestProbe(inner): flatten(inner);
			case BodyGroup(inner): flatten(inner);
			case Concat(items): Concat([ for (i in items) flatten(i) ]);
			case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _):
				final flatSep: Doc = flatten(sep);
				Concat(intersperse([ for (i in items) flatten(i) ], flatSep));
			case OptSpace(s): Text(s);
			case OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline: Empty;
			case OptSpaceSkipAfterHardline: Text(' ');
			// ω-force-flat-engine slice A: all four markers collapse —
			// outer `flatten` already applies the force-flat transform, so
			// a nested `Flatten`/`HardFlatten`/`CollapseProbe` is idempotent
			// and a nested `WrapBoundary` is moot (we commit to flat at the
			// structural level).
			case Flatten(inner), WrapBoundary(inner), HardFlatten(inner), CollapseProbe(inner), CollapseAddProbe(inner),
				CollapseBoolProbe(inner), CollapseChainProbe(inner):
				flatten(inner);
			// ω-cond-indent-policy FixedZero: render-time marker, structurally
			// transparent to the flatten transform — descend `inner`. The
			// `#`-marker col-0 re-indent is render-only and moot under a forced-
			// flat collapse.
			case ConditionalMarkerZero(inner): flatten(inner);
			// ω-cond-indent-policy AlignedDecrease: render-time marker,
			// structurally transparent to the flatten transform — descend
			// `inner`. The uniform -1 re-indent is render-only and moot under a
			// forced-flat collapse.
			case ConditionalMarkerDecrease(inner): flatten(inner);
			case IfBreak(_, _), IfWidthExceeds(_, _, _), IfFirstLineExceeds(_, _, _), IfLineExceeds(_, _, _),
				IfResidualLineExceeds(_, _, _), IfFullLineExceeds(_, _, _), IfNaturalFirstLineExceeds(_, _, _),
				IfNaturalFirstLineExceedsWithRest(_, _, _), IfNaturalFirstLineFitsOpenDelim(_, _, _),
				IfArrowContinuationFits(_, _, _, _, _), IfArrowContinuationFitsWithRest(_, _, _, _, _), IfIndentWidthExceeds(_, _, _, _),
				IfGluedFirstLineExceeds(_, _, _, _), IfTrailingCommentOverflows(_, _, _, _, _):
				// Handled above by `flattenConditional`; unreachable here, kept
				// only for switch exhaustiveness.
				Empty;
		};
	}

	/**
	 * Rebuild `d` with `f` applied to each of its direct `Doc` children,
	 * returning a childless node unchanged.
	 *
	 * Exhaustive on purpose: every wrapper and probe is rebuilt AS ITSELF, so
	 * a merged arm can never downgrade a rest-aware node to its plain sibling,
	 * and a ctor added to `Doc` fails to compile here instead of silently
	 * losing its children on the way through any caller.
	 */
	public static function mapChildren(d: Doc, f: Doc -> Doc): Doc {
		return switch d {
			case Empty, Text(_), Line(_), OptSpace(_), OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline,
				OptSpaceSkipAfterHardline:
				d;
			case Nest(n, inner): Nest(n, f(inner));
			case Group(inner): Group(f(inner));
			case GroupWithRestProbe(inner, yieldsToRest): GroupWithRestProbe(f(inner), yieldsToRest);
			case BodyGroup(inner): BodyGroup(f(inner));
			case Flatten(inner): Flatten(f(inner));
			case WrapBoundary(inner): WrapBoundary(f(inner));
			case LeadingBreak(n, inner, token): LeadingBreak(n, f(inner), token);
			case BreakCommit(brk, flat, token): BreakCommit(f(brk), f(flat), token);
			case BreakMark(inner, token): BreakMark(f(inner), token);
			case HardFlatten(inner): HardFlatten(f(inner));
			case CollapseProbe(inner): CollapseProbe(f(inner));
			case CollapseAddProbe(inner): CollapseAddProbe(f(inner));
			case CollapseBoolProbe(inner): CollapseBoolProbe(f(inner));
			case CollapseChainProbe(inner): CollapseChainProbe(f(inner));
			case ConditionalMarkerZero(inner): ConditionalMarkerZero(f(inner));
			case ConditionalMarkerDecrease(inner): ConditionalMarkerDecrease(f(inner));
			case IfBreak(brk, fl): IfBreak(f(brk), f(fl));
			case IfWidthExceeds(n, brk, fl): IfWidthExceeds(n, f(brk), f(fl));
			case IfFirstLineExceeds(n, brk, fl): IfFirstLineExceeds(n, f(brk), f(fl));
			case IfLineExceeds(n, brk, fl): IfLineExceeds(n, f(brk), f(fl));
			case IfResidualLineExceeds(n, brk, fl): IfResidualLineExceeds(n, f(brk), f(fl));
			case IfFullLineExceeds(n, brk, fl): IfFullLineExceeds(n, f(brk), f(fl));
			case IfNaturalFirstLineExceeds(n, brk, fl): IfNaturalFirstLineExceeds(n, f(brk), f(fl));
			case IfNaturalFirstLineExceedsWithRest(n, brk, fl): IfNaturalFirstLineExceedsWithRest(n, f(brk), f(fl));
			case IfNaturalFirstLineFitsOpenDelim(n, brk, fl): IfNaturalFirstLineFitsOpenDelim(n, f(brk), f(fl));
			case IfArrowContinuationFits(ei, fw, n, brk, fl): IfArrowContinuationFits(ei, fw, n, f(brk), f(fl));
			case IfArrowContinuationFitsWithRest(ei, fw, n, brk, fl): IfArrowContinuationFitsWithRest(ei, fw, n, f(brk), f(fl));
			case IfIndentWidthExceeds(fw, n, brk, fl): IfIndentWidthExceeds(fw, n, f(brk), f(fl));
			case IfGluedFirstLineExceeds(n, bi, brk, fl): IfGluedFirstLineExceeds(n, bi, f(brk), f(fl));
			case IfTrailingCommentOverflows(n, tw, code, brk, fl): IfTrailingCommentOverflows(n, tw, f(code), f(brk), f(fl));
			case Concat(items): Concat([ for (it in items) f(it) ]);
			case Fill(items, sep, tr): Fill([ for (it in items) f(it) ], f(sep), tr);
			case FillWithRestProbe(items, sep, tr): FillWithRestProbe([ for (it in items) f(it) ], f(sep), tr);
			case FillBreakAfterWrap(items, sep, tr): FillBreakAfterWrap([ for (it in items) f(it) ], f(sep), tr);
		};
	}

	/**
	 * Mark every `Text` and every `Line` leaf of `d` as VERBATIM content: the
	 * renderer reproduces a marked `Text`'s bytes exactly — including a trailing
	 * blank run a line break would otherwise strand and drop — and treats a marked
	 * `Line` as a break the author wrote rather than one the writer chose, so the
	 * blank-line cap can neither count it nor delete it. A non-null `tag` names
	 * what every `Text` of the content is; null keeps each leaf's own tag.
	 *
	 * One call at the boundary where a subtree is known to be content rather
	 * than emitted syntax beats marking each leaf: the comment path builds
	 * some of its Docs here and delegates the rest to a macro-generated
	 * writer, whose `_dt` calls no hand edit can reach.
	 */
	public static function verbatim(d: Doc, ?tag: LeafTag): Doc {
		return switch d {
			case Text(s, _, own): Text(s, true, tag ?? own);
			case Line(s, _): Line(s, true);
			case _: mapChildren(d, c -> verbatim(c, tag));
		};
	}

	/**
	 * `mapChildren`, but `d` itself when `f` hands every child back unchanged: a rewrite that touches one node copies only
	 * the path to it and shares every other subtree, so repeated rewrites of one Doc (each committed alternative a host
	 * offers) stay linear in what they change instead of copying the whole tree each time.
	 */
	public static function mapChildrenShared(d: Doc, f: Doc -> Doc): Doc {
		var changed: Bool = false;
		final out: Doc = mapChildren(d, c -> {
			final r: Doc = f(c);
			if (r != c) changed = true;
			r;
		});
		return changed ? out : d;
	}

	/**
	 * `d` with its outermost rest-aware group told to yield to the rest of its line (`Doc.GroupWithRestProbe`'s
	 * `yieldsToRest`), reached through the wrappers that only place it and through the first part of a `Concat` that holds one (a function
	 * type's parameter list ahead of its `-> ret`); any other shape is returned unchanged.
	 */
	public static function yieldsToRest(d: Doc): Doc {
		return switch d {
			case GroupWithRestProbe(inner, _): GroupWithRestProbe(inner, true);
			case WrapBoundary(inner): WrapBoundary(yieldsToRest(inner));
			case Nest(n, inner): Nest(n, yieldsToRest(inner));
			case BreakCommit(brk, flat, token): BreakCommit(yieldsToRest(brk), yieldsToRest(flat), token);
			case Concat(parts): Concat(yieldsToFirstRestPart(parts));
			case _: d;
		};
	}

	/**
	 * True iff `d`'s outermost rest-aware group yields to the rest of its line (`yieldsToRest`), reached through the same
	 * placing wrappers as `yieldsToRest` and through a `Concat` of which exactly one part holds such a group.
	 */
	public static function yieldsToItsRest(d: Doc): Bool {
		return switch d {
			case GroupWithRestProbe(_, yields): yields == true;
			case WrapBoundary(inner), Nest(_, inner), BreakCommit(_, inner, _): yieldsToItsRest(inner);
			case Concat(parts): parts.filter(yieldsToItsRest).length == 1;
			case _: false;
		};
	}

	/**
	 * Flatten a conditional `If*` kind by descending into its flat branch, or
	 * `null` when `d` is not an `If*`. Every variant forwards to its flat side —
	 * the broken branch is moot once an outer `flatten` commits to flat shape.
	 * Split out of `flatten` to keep it under the complexity threshold.
	 */
	private static function flattenConditional(d: Doc): Null<Doc> {
		return switch d {
			case IfBreak(_, fl): flatten(fl);
			case IfWidthExceeds(_, _, fl): flatten(fl);
			case IfFirstLineExceeds(_, _, fl): flatten(fl);
			case IfLineExceeds(_, _, fl): flatten(fl);
			case IfResidualLineExceeds(_, _, fl): flatten(fl);
			case IfFullLineExceeds(_, _, fl): flatten(fl);
			case IfNaturalFirstLineExceeds(_, _, fl), IfNaturalFirstLineExceedsWithRest(_, _, fl): flatten(fl);
			case IfNaturalFirstLineFitsOpenDelim(_, _, fl): flatten(fl);
			case IfArrowContinuationFits(_, _, _, _, fl), IfArrowContinuationFitsWithRest(_, _, _, _, fl),
				IfIndentWidthExceeds(_, _, _, fl), IfGluedFirstLineExceeds(_, _, _, fl), IfTrailingCommentOverflows(_, _, _, _, fl):
				flatten(fl);
			case _: null;
		};
	}

	/** `parts` with only the first part that reaches a rest-aware group told to yield: a later group stays as it was. */
	private static function yieldsToFirstRestPart(parts: Array<Doc>): Array<Doc> {
		var done: Bool = false;
		return parts.map(p -> {
			if (done || !reachesRestGroup(p)) return p;
			done = true;
			yieldsToRest(p);
		});
	}

	/** True iff `yieldsToRest` finds a rest-aware group in `d`, by the same walk. */
	private static function reachesRestGroup(d: Doc): Bool {
		return switch d {
			case GroupWithRestProbe(_, _): true;
			case WrapBoundary(inner), Nest(_, inner), BreakCommit(inner, _, _): reachesRestGroup(inner);
			case Concat(parts): parts.filter(reachesRestGroup).length > 0;
			case _: false;
		};
	}

}
