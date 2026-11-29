package anyparse.core;

import anyparse.core.LeafTag.DelimiterLeaf;
import anyparse.format.IndentChar;

using StringTools;

/**
	Render-local mutable carrier for the `render` layout loop's scalar
	accumulators plus the immutable run config. A fresh instance is built
	per `render` call (never a static / Renderer field — invariant #1), so
	the emit helpers can mutate the shared state by reference instead of
	threading eight accumulators through every signature.
**/
private typedef RenderCtx = {
	final buf: StringBuf;
	final indentChar: IndentChar;
	final tabWidth: Int;
	final lineEnd: String;
	final trailingWhitespace: Bool;
	// One indent level in columns under a `ConditionalMarkerDecrease` scope.
	final markerDecreaseUnit: Int;
	// Buffer offsets at which a `lineEnd` reached `buf` as CONTENT rather than
	// as a layout line break the renderer chose: inside a `Text` node's own
	// bytes (a multi-line string literal, a block comment the normalizer hands
	// over whole), or as a `Line` the comment path marked verbatim (the
	// interior breaks of a comment the normalizer re-indents line by line).
	// Ascending by construction (appended in emit order, and nothing is ever
	// removed from `buf`). Read only by `capConsecutiveBlanks`, which must not
	// count such a newline as a blank line: it is a byte of the program.
	final textLineEnds: Array<Int>;
	var col: Int;
	var pendingIndent: Int;
	var pendingOptSpace: Null<String>;
	// The trailing blank run held back from the last non-verbatim `Text`
	// committed on the current line. Already counted in `col` (so no layout
	// decision sees it move); written by the next content append, dropped by
	// the line break that would otherwise strand it. See `flushTrailBlank`.
	var pendingTrailBlank: Null<String>;
	var pendingHardline: Int;
	var lastEmit: LastEmit;
	var lineCount: Int;
	// The lines written when the last `LineSpan.begin` rendered, or -1 before the first.
	var spanStart: Int;
	var markerZeroDepth: Int;
	var markerDecreaseDepth: Int;
};

/**
	The three widths `Renderer.embeddedLineWidths` reports for one Doc: the
	first and last physical line of a VERBATIM multi-line token (`first` /
	`last`, both `-1` when the shape does not apply), and `condSpliceFirstLine`
	— the same first-line measurement for a conditional-compilation splice
	operand whose break is a real hardline rather than a `Text`-embedded
	newline. Named because three signatures carry it; see the function's own
	doc for what each `-1` means and which caller reads which field.
**/
private typedef EmbeddedLineWidths = { final first: Int; final last: Int; final condSpliceFirstLine: Int; };

/**
 * The probe a sibling-aware rest-of-stack walk measures FOR
 * (`Renderer.siblingRestStep`): `width` is the render budget, `col` the column
 * the rest starts at when the probe keeps its content glued, or a lower bound
 * of it, and `exactCol` whether every column the walk derives from `col` is the
 * one render will reach or a lower bound of it, which the column-dependent
 * predictions need: each asks whether a later construct does NOT fit from its
 * column, so a lower column only makes the prediction stricter.
 *
 * `groupAsker` says the asker is a `GroupWithRestProbe` rather than an
 * `IfFullLineExceeds`, and it changes two things. A later full-line probe is
 * not a break point: it opens on the width of its whole line, which holds the
 * group's own flat content, so it may open only BECAUSE the group stayed flat,
 * and charging the group just its head would trade the group's break for a
 * worse one later on the line. A group that yields to its rest (`flatAsker`)
 * asks for exactly that trade, so on its second ask the probe is a break point.
 * And a later rest-aware group keeps the column:
 * it renders flat as measured, or it breaks and so ends the asker's line before
 * anything after it, where no column matters to the asker any more.
 */
private typedef RestSibling = {

	final width: Int;
	final col: Int;
	final exactCol: Bool;
	final groupAsker: Bool;

	/**
	 * Set only for an asker whose break side is a lone line break (`breaksLineAlone`): the column the rest ends at
	 * laid flat on the asker's BROKEN side, the line as it stands without the asker. A later break decided on that
	 * line exists whether or not the asker glues, so only such a break ends the asker's line; one the glue alone
	 * would cause must not.
	 */
	final ?lineEnd: Int;

	/**
	 * Set with `lineEnd`: how far right of `col` the rest begins on the glued side. Such an asker's `col` is the
	 * broken side's line start, so each width probe in the rest decides the layout it takes without the glue.
	 */
	final ?glue: Int;

	/**
	 * Set for the second ask of a group that yields to its rest (`Doc.GroupWithRestProbe`): `col` is where the
	 * asker's FLAT layout leaves the rest, so a fill that does not fit from its column wraps on this very line and
	 * the line ends after the fill's first item.
	 */
	final ?flatAsker: Bool;

};

/**
	What the routes a sibling-aware rest walk did NOT take add to the line
	(`Renderer.recordRoute`): whether the walk is still on the path render takes
	(`onPath`), the widest line an untaken route ends on (`altLine`), the extra
	width of untaken routes that run on (`surplus`), whether a prediction ended the walk, the one case that
	answers the widest route, and the inner-stack heights above which a run-on route suspends predictions.
**/
private typedef RestRoutes = {
	var onPath: Bool;
	var altLine: Int;
	var surplus: Int;
	var endedByPrediction: Bool;
	final suspendedAbove: Array<Int>;
};

/**
 * One node of a render-state walk (`rendersAsMeasured`, `alternativeLineWidth`,
 * through `pushRouteChildren`) with the state it is reached in: whether soft
 * breaks around it render flat (`grouped`), and whether it sits in a force-flat
 * or a hard force-flat region.
 */
private typedef RouteEntry = {
	final doc: Doc;
	final grouped: Bool;
	final forceFlat: Bool;
	final hardFlat: Bool;
};

/**
	The routes an `alternativeLineWidth` walk found: the widest line one of them
	ends on (`ends`) and the widest width one runs on with past the walked node
	(`cont`), each negative when no route does.
**/
private typedef RouteWidths = { final ends: Int; final cont: Int; };

/**
	Layout mode for a `Doc` frame: flat (line breaks become their flat
	replacement) or broken (line breaks become real newlines).
**/
private enum Mode {
	MFlat;
	MBreak;
}

/**
	Classifies the last byte committed to the output buffer. Drives the
	collision/glue decisions made by `OptHardline` and
	`OptHardlineSkipAtOpenDelim` when their `\n+indent` would be redundant
	or would break a deliberate open-delim glue.

	The three states are mutually exclusive — replaces a prior pair of
	parallel `lastEmittedWasHardline`/`lastEmittedWasOpenDelim` Bool flags
	whose mutex was a convention, not type-enforced.

	- `Other` — initial state and after any non-hardline, non-open-delim
	  emit (Text not ending in `(`/`[`/`{`, in-flat `Line` content,
	  `OptSpace` flush). Both opt-hardline ctors emit `\n+indent`.
	- `Hardline` — a `\n` was just written (break-mode `Line`,
	  `OptHardline` emit, or `OptHardlineSkipAtOpenDelim` emit). Both
	  opt-hardline ctors drop their own `\n` (collision avoidance) but
	  may still update `pendingIndent`/`col` to the inner emitter's more-
	  specific indent.
	- `OpenDelim` — last byte is `(`, `[`, or `{`.
	  `OptHardlineSkipAtOpenDelim` drops its `\n+indent` so the next
	  emission glues directly to the open delim (used by chain shapes
	  to honour source `(<chain>` vs `(\n<chain>` distinctions).
**/
private enum LastEmit {
	Other;
	Hardline;
	OpenDelim;
}

/**
	Index of the first byte of `s`'s trailing run of spaces and tabs, or
	`s.length` when it ends in neither. `0` means the whole string is blank.

	A String scan rather than a rendering step, so it sits at module level
	instead of on `Renderer` — which is already at the 50-member cap
	`oversized-type` enforces, so a 51st would report on top of the
	line-count warning that type has carried for a while.
**/
private function trailBlankStart(s: String): Int {
	var i: Int = s.length;
	while (i > 0) {
		final c: Int = s.fastCodeAt(i - 1);
		if (c != ' '.code && c != '\t'.code) break;
		i--;
	}
	return i;
}

/**
	Index of the first byte at or after `at` that is neither a space nor a tab —
	the forward twin of `trailBlankStart` above, and the whole of what
	`capConsecutiveBlanks` needs in order to look ACROSS a blank row that carries
	the block's indent (`WriteOptions.trailingWhitespace`).

	Deliberately blind to `\r`: with `lineEnd == "\r\n"` a `\r` is the first byte
	of the line end itself, and skipping it as whitespace would leave the caller
	comparing a bare `\n` against a two-byte `lineEnd` and reading the run as
	finished.

	A String scan rather than a rendering step, so it sits at module level beside
	its twin for the same reason — `Renderer` is at the 50-member cap
	`oversized-type` enforces.
**/
private function blankRunEnd(s: String, at: Int): Int {
	final n: Int = s.length;
	var i: Int = at;
	while (i < n) {
		final c: Int = s.fastCodeAt(i);
		if (c != ' '.code && c != '\t'.code) break;
		i++;
	}
	return i;
}

/**
	Append to `ctx.textLineEnds` the buffer offset of every `lineEnd` inside
	`body`, which the caller is about to append to `ctx.buf`.

	One of the two places the renderer learns that a newline is program content
	rather than layout. `emitText` is the sole writer of `Text` bytes that can
	hold a line end (`commitTrailBlank` writes some too, but a held run is
	spaces and tabs by construction), so this covers every content newline that
	arrives inside a leaf; `emitLine` records the other kind directly — a break
	the comment path marked verbatim. See `capConsecutiveBlanks` for who reads
	them and why.

	A module-level function rather than a `Renderer` member for the same reason
	as `trailBlankStart` above — that type already sits on the 50-member cap
	`oversized-type` enforces.
**/
private function recordTextLineEnds(ctx: RenderCtx, body: String): Void {
	final le: String = ctx.lineEnd;
	if (le.length == 0) return;
	var at: Int = body.indexOf(le);
	if (at < 0) return;
	final base: Int = ctx.buf.length;
	while (at >= 0) {
		ctx.textLineEnds.push(base + at);
		at = body.indexOf(le, at + le.length);
	}
}

/**
	Emits `indent` columns worth of leading whitespace. When
	`indentChar=Tab`, this is `floor(indent / tabWidth)` tabs followed
	by `indent mod tabWidth` spaces — in the clean case where every
	`Nest` value is a multiple of `tabWidth`, the remainder is zero
	and output is pure tabs.

	A pure `StringBuf` append that knows nothing about the render state, so it
	sits at module level beside the three scans above for the same reason —
	`Renderer` is at the 50-member cap `oversized-type` enforces, and
	`breakLine` took the slot it used to hold.
**/
private inline function writeIndent(buf: StringBuf, indent: Int, indentChar: IndentChar, tabWidth: Int): Void {
	if (indentChar == Tab && tabWidth > 0) {
		final tabs: Int = Std.int(indent / tabWidth);
		final rem: Int = indent - tabs * tabWidth;
		for (_ in 0...tabs) buf.add('\t');
		for (_ in 0...rem) buf.add(' ');
	} else {
		for (_ in 0...indent) buf.add(' ');
	}
}

/**
	One frame on the rendering stack. Carries the indent and mode that applies
	to the doc it references.

	When `fillRest != null` the frame is a Fill continuation: the renderer
	resumes a `Doc.Fill` after `items[fillIdx-1]` has finished rendering and
	must decide how to lay out `items[fillIdx]` based on the current column.
	`doc` is `Empty` for these frames.
**/
@:nullSafety(Strict)
private class Frame {

	public var indent: Int;
	public var mode: Mode;
	public var doc: Doc;
	public var fillRest: Null<Array<Doc>>;
	public var fillIdx: Int;
	public var fillSep: Null<Doc>;
	public var fillTailReserve: Int;

	/**
	 * ω-fill-break-after-wrap: the render's physical-line count at the moment
	 * item `fillIdx - 1` STARTS rendering (snapshotted when this continuation
	 * frame is pushed). At resumption the renderer compares it to the current
	 * `lineCount`: a higher count means item `fillIdx - 1` emitted a newline
	 * while rendering — it self-wrapped past its continuation line — so the
	 * separator before item `fillIdx` is forced to break, matching fork's
	 * flat-width `lineLength` overflow accounting. `-1` disables the check
	 * (the legacy per-item-fit probe alone decides), preserving byte-identical
	 * behavior for every Fill not opting in.
	 */
	public var fillLineStart: Int;

	/**
	 * Rest-of-stack-aware per-item-fit flag (ω-fill-rest-probe). When
	 * `true`, the FillCont resumption probe at the top of the dispatch
	 * loop subtracts `flatTokenWidthOfRestStack(stack)` from the budget
	 * so the LAST packed item leaves room for content trailing the Fill
	 * subtree on the same rendered line — mirrors fork's
	 * `wrapFillLine2AfterLast` `lengthAfter` accounting at the Fill
	 * primitive layer. Set by entry from `Doc.FillWithRestProbe` ctor;
	 * default `false` keeps every existing call-site unchanged.
	 */
	public var fillRestProbe: Bool;

	/**
	 * Force-flat propagation flag (ω-force-flat-engine, slice B). When
	 * `true`, the renderer treats every `Group` / `BodyGroup` as if it
	 * had chosen `MFlat` (skipping `fitsFlat`), picks the flat branch of
	 * every `IfBreak` / `If*Exceeds`, collapses `Fill` to a plain sep-
	 * joined emit, drops `OptHardline*` entirely, and renders `Line(flat)`
	 * as plain text regardless of `mode`. Entered via `Doc.Flatten(inner)`;
	 * reset via `Doc.WrapBoundary(inner)` so nested wrap-cascade outputs
	 * decide independently inside a parent's force-flat region. Default
	 * `false` keeps every existing call-site unchanged.
	 */
	public var forceFlat: Bool;

	/**
	 * Hard-force-flat flag (ω-hardflatten / increment-2). When `true`, the
	 * frame is inside a `Doc.HardFlatten` region: `forceFlat` is also `true`
	 * (the hard region is a force-flat region), BUT an inner `WrapBoundary`
	 * does NOT reset `forceFlat` — it keeps `forceFlat` (and `hardFlat`)
	 * propagating downward. Entered via `Doc.HardFlatten(inner)`; never
	 * reset (the region survives every `WrapBoundary` until the subtree
	 * drains). Default `false` keeps every existing call-site unchanged.
	 */
	public var hardFlat: Bool;

	/**
	 * Conditional-marker-zero pop sentinel (ω-cond-indent-policy FixedZero).
	 * A frame with `popMarkerZero = true` carries `doc = Empty` and exists
	 * solely to decrement the render-local `markerZeroDepth` counter once a
	 * `ConditionalMarkerZero(inner)`'s `inner` has fully drained.
	 * `ConditionalMarkerZero(inner)` pushes this sentinel FIRST, then `inner`
	 * — LIFO drains `inner` (and everything it pushes above the sentinel)
	 * before the sentinel surfaces, so the decrement lands exactly at scope
	 * exit. Default `false`.
	 */
	public var popMarkerZero: Bool;

	/**
	 * Conditional-marker-decrease pop sentinel (ω-cond-indent-policy
	 * AlignedDecrease). A frame with `popMarkerDecrease = true` carries
	 * `doc = Empty` and exists solely to decrement the render-local
	 * `markerDecreaseDepth` counter once a `ConditionalMarkerDecrease(inner)`'s
	 * `inner` has fully drained. `ConditionalMarkerDecrease(inner)` pushes this
	 * sentinel FIRST, then `inner` — LIFO drains `inner` (and everything it
	 * pushes above the sentinel) before the sentinel surfaces, so the
	 * decrement lands exactly at scope exit. Default `false`.
	 */
	public var popMarkerDecrease: Bool;

	public inline function new(indent: Int, mode: Mode, doc: Doc, forceFlat: Bool = false, hardFlat: Bool = false) {
		this.indent = indent;
		this.mode = mode;
		this.doc = doc;
		this.forceFlat = forceFlat;
		this.hardFlat = hardFlat;
		fillRest = null;
		fillIdx = 0;
		fillSep = null;
		fillTailReserve = 0;
		fillRestProbe = false;
		fillLineStart = -1;
		popMarkerZero = false;
		popMarkerDecrease = false;
	}

	public static inline function fillCont(
		indent: Int, rest: Array<Doc>, idx: Int, sep: Doc, tailReserve: Int, forceFlat: Bool = false, restProbe: Bool = false,
		hardFlat: Bool = false, lineStart: Int = -1
	): Frame {
		final f: Frame = new Frame(indent, MBreak, Empty, forceFlat, hardFlat);
		f.fillRest = rest;
		f.fillIdx = idx;
		f.fillSep = sep;
		f.fillTailReserve = tailReserve;
		f.fillRestProbe = restProbe;
		f.fillLineStart = lineStart;
		return f;
	}

	/**
	 * Whether the line provably ends right after a one-line flat form `flatDoc` (first-line width `firstLine`) that
	 * reaches the render width at the pen (`atWidth`, no separator pending): the pending frames, before any text, reach a
	 * hard line, a fill's next gap with nothing of its separator left on the line (no further item fits after a full
	 * row), or the end of the document. A soft `Line` or anything not yet laid out could keep text on the line: no.
	 */
	public static function lineEndsAfter(stack: Array<Frame>, flatDoc: Doc, firstLine: Int, atWidth: Bool): Bool {
		if (!atWidth || firstLine != DocMeasure.flatTokenWidth(flatDoc)) return false;
		var j: Int = stack.length - 1;
		while (j >= 0) {
			final f: Frame = stack[j--];
			final sep: Null<Doc> = f.fillSep;
			final leads: Null<Bool> = f.fillRest != null ? (sep == null ? true : leadsWithBreak(sep, true)) : leadsWithBreak(f.doc, false);
			if (leads != null) return leads;
		}
		return true;
	}

	/**
	 * Whether `d` emits a line break first (`true`; a soft `Line` counts only when `soft`), text first (`false`), or nothing (`null`).
	 */
	private static function leadsWithBreak(d: Doc, soft: Bool): Null<Bool> {
		return switch d {
			case Empty: null;
			case Text(s, _, _): s.length == 0 ? null : false;
			case Line(flat, _):
				soft || flat == '\n';
			case Nest(_, inner): leadsWithBreak(inner, soft);
			case Concat(items):
				var lead: Null<Bool> = null;
				for (item in items) {
					lead = leadsWithBreak(item, soft);
					if (lead != null) break;
				}
				lead;
			case _: false;
		}
	}

}

/**
	Lays out a `Doc` into a string within a target line width.

	Algorithm: a single top-down traversal with an explicit stack. For each
	`Group`, the renderer runs `fitsFlat` — a fast simulation that counts the
	flat width of the group's content — and chooses between flat and broken
	mode based on whether it fits within `width - currentColumn`.

	This is simpler than Wadler's full continuation look-ahead and ignores
	what comes after a group when deciding; in exchange, it is straightforward
	and fast. Multi-group look-ahead can be added later if real-world
	grammars expose it as a problem.

	Oversized and staying that way, on purpose. This type carries an `oversized-type`
	warning for its line count and sits on the member cap, so the String scans above it are
	module-level functions and each new member costs one. A split was tried and refused:
	`hxq clusters Renderer src/anyparse/core` puts most members in ONE component, and the
	only layer that even LOOKS separable — the pure-Doc width family (`fitsFlat`,
	`flatTokenWidth*`, `natural*`, `restNodeWidth`, `embeddedLineWidths`) — leaves the type
	over the line cap anyway, and three of its members build `Frame` / `MFlat`, so the cut
	would export two of this module's four private state types. One algorithm, one file, one
	warning — a real decomposition needs the state types designed for it, not a member list
	carved to reach a number.
**/
@:nullSafety(Strict)
class Renderer {

	/** How deep `alternativeLineWidth` follows nested two-sided nodes before it gives up. */
	private static inline final MAX_ROUTE_DEPTH: Int = 4;

	/**
		Render a `Doc` tree to a string at the given `width`, indenting with
		`indentChar` (tab width `tabWidth`). `lineEnd` is the newline sequence;
		`finalNewline` appends one trailing `lineEnd` when missing;
		`maxConsecutiveBlanks` (>= 0) caps runs of blank lines.

		The blank-line handling: a break-mode `Line` leaves its indent pending;
		if the next emit is another break-mode `Line` (an empty row) the prior
		pending indent is overwritten before any tab is written, so the blank
		row carries no trailing whitespace. The pending indent is only ever
		silently discarded — this is exactly what blank lines need (no
		trailing tabs on empty rows). Same effect every mature pretty-printer
		(prettier, black, rustfmt) achieves with a trailing-whitespace strip
		pass, but in O(1) extra space and a single traversal.

		`trailingWhitespace` inverts that blank-line discard: when `true`,
		a pending indent left by the prior break-mode `Line` is flushed
		before the next `lineEnd` instead of being overwritten, so blank
		rows carry the surrounding block's indent. Opt-in knob driven by
		`WriteOptions.trailingWhitespace` — haxe-formatter's
		`indentation.trailingWhitespace: true` layout.
	**/
	public static function render(
		doc: Doc, width: Int, indentChar: IndentChar = Space, tabWidth: Int = 1,
		// ω-cond-indent-policy AlignedDecrease: columns per indent level when
		// `indentChar == Space` (mirrors `WriteOptions.indentSize`). Only read to
		// size the uniform `-1` shift inside a `ConditionalMarkerDecrease` scope;
		// in Tab mode the level unit is `tabWidth` and this is ignored. Defaulted
		// so pre-existing callers stay source-compatible.
		indentSize: Int = 1,
		lineEnd: String = '\n', finalNewline: Bool = false, trailingWhitespace: Bool = false, maxConsecutiveBlanks: Int = -1,
		?decisions: Array<{ node: Doc, crosses: Bool, ?indent: Int }>
	): String {
		// ω-collapse-commit (increment-2): when `decisions != null` this is a
		// MEASURE-ONLY pass driven by `CollapsePass.run`. At every
		// `IfFullLineExceeds` node the renderer records the `crosses` boolean
		// keyed by the node's identity, so the Doc→Doc collapse pass can read
		// which expression parens WOULD open at their true render column —
		// then commit the open + chain-glue in a rewritten Doc (breaking the
		// branch-blind circular coupling between paren-open and chain-break).
		// `null` (the generated `write` call site) leaves render unchanged.
		final stack: Array<Frame> = [new Frame(0, MBreak, doc)];
		// Render-local mutable carrier of the scalar layout accumulators plus
		// the run config (NOT a static / Renderer field — invariant #1). The
		// emit helpers mutate it by reference; the push helpers read it. See
		// the `RenderCtx` typedef for the per-field semantic (pending-indent /
		// pending-opt-space / forward-hardline slots, the `lastEmit` byte
		// classifier, the physical `lineCount`, and the two marker-scope depths).
		final ctx: RenderCtx = {
			buf: new StringBuf(),
			indentChar: indentChar,
			tabWidth: tabWidth,
			lineEnd: lineEnd,
			trailingWhitespace: trailingWhitespace,
			// One indent level in columns under a `ConditionalMarkerDecrease`
			// scope: `indentSize` in Space mode, `tabWidth` in Tab mode (matches
			// the writer's `_dn(_cols, …)` body-nest unit).
			markerDecreaseUnit: indentChar == Space ? indentSize : tabWidth,
			textLineEnds: [],
			col: 0,
			pendingIndent: -1,
			pendingOptSpace: null,
			pendingTrailBlank: null,
			pendingHardline: -1,
			lastEmit: Other,
			lineCount: 0,
			spanStart: -1,
			markerZeroDepth: 0,
			markerDecreaseDepth: 0
		};

		while (stack.length > 0) {
			final f: Null<Frame> = stack.pop();
			if (f == null) break;
			// ω-cond-indent-policy FixedZero: pop sentinel. A
			// `ConditionalMarkerZero` frame pushed this `doc=Empty` sentinel
			// BEFORE its `inner`; by the time it surfaces, `inner` has fully
			// drained, so the matching depth increment is undone here at scope
			// exit. Emit nothing.
			if (f.popMarkerZero) {
				if (ctx.markerZeroDepth > 0) ctx.markerZeroDepth--;
				continue;
			}
			// ω-cond-indent-policy AlignedDecrease: pop sentinel. A
			// `ConditionalMarkerDecrease` frame pushed this `doc=Empty` sentinel
			// BEFORE its `inner`; by the time it surfaces, `inner` has fully
			// drained, so the matching depth increment is undone here at scope
			// exit. Emit nothing.
			if (f.popMarkerDecrease) {
				if (ctx.markerDecreaseDepth > 0) ctx.markerDecreaseDepth--;
				continue;
			}
			if (f.fillRest != null) {
				// Fill continuation frame: decide whether the next item packs
				// onto the current line or breaks, pushing the item + separator
				// (+ next continuation) frames. Reads `ctx.col`/`ctx.lineCount`.
				resumeFill(ctx, f, stack, width);
				continue;
			}
			switch (f.doc) {
				case Empty, Text(_), Line(_), OptSpace(_), OptSpaceSkipAfterHardline, OptHardline, OptHardlineSkipAtOpenDelim,
					OptHardlineSkipBeforeHardline:
					// Content-emitting leaf ctors — mutate the scalar layout
					// accumulators (buf / col / pending* / lastEmit / lineCount).
					// Delegated to the static `emitLeaf` on the `ctx` carrier.
					emitLeaf(ctx, f);
				case Nest(_, _), BreakCommit(_, _), LeadingBreak(_, _), Concat(_), Group(_), BodyGroup(_), GroupWithRestProbe(_),
					Flatten(_), WrapBoundary(_), HardFlatten(_), CollapseProbe(_), BreakMark(_, _):
					// Structural / descend arms — no scalar layout mutation, only
					// frame pushes. Delegated to the static `pushStructural` (reads
					// `col`/`width`/`f`, writes `stack`). See that helper for each
					// per-ctor semantic.
					pushStructural(f, stack, ctx.col, pendingSpaceWidth(ctx), width, decisions);
				case IfIndentWidthExceeds(spanWidth, _, left, same) if (LineSpan.holds(spanWidth)):
					pushLineSpan(ctx, f, stack, spanWidth, left, same);
				case IfBreak(_, _), IfWidthExceeds(_, _, _), IfFirstLineExceeds(_, _, _), IfLineExceeds(_, _, _),
					IfResidualLineExceeds(_, _, _), IfFullLineExceeds(_, _, _), IfNaturalFirstLineExceeds(_, _, _),
					IfNaturalFirstLineExceedsWithRest(_, _, _), IfNaturalFirstLineFitsOpenDelim(_, _, _),
					IfArrowContinuationFits(_, _, _, _, _), IfArrowContinuationFitsWithRest(_, _, _, _, _),
					IfIndentWidthExceeds(_, _, _, _), IfGluedFirstLineExceeds(_, _, _, _), IfTrailingCommentOverflows(_, _, _, _, _):
					pushExceedsBranch(f, stack, ctx.col, pendingSpaceWidth(ctx), width, decisions);
				case Fill(_, _, _), FillWithRestProbe(_, _, _), FillBreakAfterWrap(_, _, _):
					// Fill family — per-item / all-flat layout, no scalar layout
					// mutation (reads `lineCount` for the break-after-wrap snapshot,
					// writes `stack`). Delegated to the static `pushFill`.
					pushFill(f, stack, ctx.lineCount);
				case CollapseAddProbe(_), CollapseBoolProbe(_), CollapseChainProbe(_):
					// Collapse-probe markers — pure render pass-through that records a
					// measure-only decision (reads `col`/`decisions`, writes
					// `decisions`/`stack`). Delegated to the static `pushCollapseProbe`.
					pushCollapseProbe(f, stack, ctx.col, decisions);
				case ConditionalMarkerZero(inner):
					// ω-cond-indent-policy FixedZero: enter a marker-zero scope.
					// Increment the render-local depth so the Text-flush re-indents
					// `#`-leading fresh lines to column 0, then push a
					// `popMarkerZero` sentinel BELOW `inner` so the depth unwinds
					// exactly at scope exit (LIFO: `inner` and everything it spawns
					// drain before the sentinel surfaces). Layout-transparent
					// otherwise — `inner` renders at the same indent/mode/force-flat
					// as the wrapper frame; only the `#`-marker lines move.
					ctx.markerZeroDepth++;
					final popMz: Frame = new Frame(f.indent, f.mode, Empty, f.forceFlat, f.hardFlat);
					popMz.popMarkerZero = true;
					stack.push(popMz);
					stack.push(new Frame(f.indent, f.mode, inner, f.forceFlat, f.hardFlat));
				case ConditionalMarkerDecrease(inner):
					// ω-cond-indent-policy AlignedDecrease: enter a marker-decrease
					// scope. Increment the render-local depth so the Text-flush
					// shifts EVERY fresh line one indent level shallower, then push a
					// `popMarkerDecrease` sentinel BELOW `inner` so the depth unwinds
					// exactly at scope exit (LIFO: `inner` and everything it spawns
					// drain before the sentinel surfaces). Layout-transparent
					// otherwise — `inner` renders at the same indent/mode/force-flat
					// as the wrapper frame; only the per-line `-1` shift applies.
					ctx.markerDecreaseDepth++;
					final popMd: Frame = new Frame(f.indent, f.mode, Empty, f.forceFlat, f.hardFlat);
					popMd.popMarkerDecrease = true;
					stack.push(popMd);
					stack.push(new Frame(f.indent, f.mode, inner, f.forceFlat, f.hardFlat));
			}
		}

		final raw: String = ctx.buf.toString();
		final capped: String = maxConsecutiveBlanks >= 0 ? capConsecutiveBlanks(raw, lineEnd, maxConsecutiveBlanks, ctx.textLineEnds) : raw;
		return finalNewline && !capped.endsWith(lineEnd) ? capped + lineEnd : capped;
	}

	/**
	 * Width of the `OptSpace` still pending at the current pen — content that is
	 * NOT yet in `ctx.col` but lands on the same physical line as whatever is
	 * emitted next. Fed to the column-aware push helpers so their fit probes
	 * measure the full line (see `pushStructural` / `pushExceedsBranch`).
	 */
	private static inline function pendingSpaceWidth(ctx: RenderCtx): Int {
		return ctx.pendingOptSpace != null ? ctx.pendingOptSpace.length : 0;
	}

	/**
	 * ω-glue-width gates 2 and 3: would moving a glued body to `brokenIndent`
	 * be worth it? Answered off ONE natural first-line re-measure of the glued
	 * Doc, taken as if the pen sat one column LEFT of `brokenIndent` — the walk
	 * spends that column on the glue separator (`OptSpace(' ')`, which every
	 * `BodyFit.glueLayout` caller puts first in the glued shape) and the body
	 * then lands exactly on the indent it would break to. `broken -
	 * brokenIndent` is therefore the body's own first-line width there.
	 *
	 * Two ways to answer no, each closing a measured hole:
	 *
	 *  - `broken > n` — still over-wide after the move, so the move fixes
	 *    nothing and only costs a line and an indent level. Mirrors the fit-gate
	 *    in `collapseParenCommitsOpen`: when the inner cannot be made a single
	 *    fitting line, opening does not help. This is also what absorbs the
	 *    measurer's own slop — `naturalWidthStructural` resolves the
	 *    `IfFirstLineExceeds` probe family on its FLAT side, so a body whose
	 *    bracket opens through one measures a few columns too wide, and without
	 *    this test that slop broke a `return <ternary>` whose rendered line sat
	 *    exactly at the limit.
	 *  - `broken <= brokenIndent + 1` — the body would put at most ONE column on
	 *    that line: it breaks right after its own opening token. A statement
	 *    block, or a literal already committed to breaking, gives the header
	 *    back only those columns and strands its `{` on a line of its own. The
	 *    same reasoning `selfBreakingBraceBody` applies to the arrow-body
	 *    marker, though not the same predicate — that one also demands a
	 *    `{`-leading body and reads a flat measurer, while this is a pure width
	 *    test and refuses any one-column first line. Constructed (a `case` label
	 *    ALREADY past the limit whose body is a block) the move came out
	 *    strictly worse than the glue.
	 */
	private static inline function brokenBodyIsWorthMoving(flatDoc: Doc, brokenIndent: Int, n: Int, width: Int): Bool {
		final broken: Int = naturalFirstLineWidth(flatDoc, brokenIndent - 1, brokenIndent, width);
		return broken <= n && broken > brokenIndent + 1;
	}

	/**
	 * omega-arrow-block-body-open: does `flatDoc` — the FLAT side of an
	 * `@:fmt(arrowBodyLineWrap)` arrow-body marker — open with `{` and break
	 * IMMEDIATELY after it, before any other token? That is the population whose head
	 * line the body terminates by itself, so an extra break after `->` shortens
	 * nothing: a multi-statement block, or a `{ … }` literal whose own wrap cascade
	 * committed to breaking at build time.
	 *
	 * All three conjuncts are load-bearing, each closing a hole:
	 *
	 *  - `{`-leading alone is NOT "is a block". `x -> { a: 1, b: 2 }` is an object
	 *    literal whose flat doc also starts with `{`, and a FLAT one rides the head
	 *    line in full, so breaking after `->` genuinely shortens it. Suppressing that
	 *    break pushes such a literal past the line budget.
	 *  - `hasForcedBreak` alone is not enough either, in BOTH directions. A non-brace
	 *    body that breaks internally still gains a shorter head line from the arrow
	 *    break; and a `{`-leading body can break somewhere OTHER than right after `{`
	 *    — under a no-wrap object-literal rule `{ onDone: () -> { … }, tag: 1 }` has
	 *    a forced hardline (the inner block's) while its head line runs on, and it
	 *    overruns the budget too.
	 *  - `flatTokenWidthFirstLine(flatDoc) <= 1` is what states "breaks before any
	 *    other token": a statement block sits behind a `BodyGroup` whose
	 *    committed-prefix answer is its bare `{`, and a self-breaking object literal
	 *    measures its `{` and then the hardline — both stay in the population, while
	 *    the run-on literal above measures its whole head run and drops out.
	 *
	 * Read STRUCTURALLY — all three walkers resolve every conditional on its flat
	 * side — so no render-time width measurement can change which arm a construct
	 * takes. That is a deliberate limit: an object literal that breaks only AT RENDER
	 * TIME (its own `Group` losing a width probe) answers `false` here, takes the
	 * arrow break, and then breaks anyway, so its `{` still lands alone. The gate
	 * removes most stranded opens and adds no over-width line; the ones it leaves are
	 * all that band, and no line of an object-literal rendering changes. Closing them
	 * needs a width-aware answer, which would make this guard disagree with the two
	 * natural walks that resolve the same marker without a rest-stack term.
	 *
	 * THE THRESHOLD'S SLACK. `<= 0` flips pinned `HxArrowBlockBodyOpenSliceTest`
	 * cases, so the lower side is held; ABOVE it the threshold has a wide band of
	 * unguarded slack, because the whole admitted population sits EXACTLY on `<= 1`
	 * and nothing between there and such a literal's own head width separates
	 * them. That upper side is closed by
	 * `BodyGroupPrefixChargeConsumerTest.testArrowMarkerAdmitsExactlyOneColumn`,
	 * which rejects a `{a`-headed Doc at width 2 with the other two conjuncts
	 * asserted TRUE on that same Doc, so the width is the only thing that can
	 * reject it.
	 *
	 * SECOND CONSUMER of the charged answer (the first is the `IfFirstLineExceeds`
	 * probe), and why no end-to-end fixture can pin THAT. Reverting the charge here
	 * alone — reading `flatTokenWidthFirstLineWithBreak(flatDoc, false).width`
	 * instead — leaves the whole suite green and the corpus byte-identical: a
	 * statement block measures 0 deferred and 1 charged, and `<= 1` admits both. No
	 * input separates them either, since a discriminating one needs two or more
	 * columns of content AFTER a committed `BodyGroup` on the same first line and
	 * the arrow-body marker never emits that shape. The two ANSWERS are therefore pinned
	 * directly, by `BodyGroupPrefixChargeConsumerTest`
	 * `.testBlockBodyChargesItsBareBrace`. Read that as what it is: the walk's
	 * arithmetic is pinned, the CHOICE this line makes between the two is not, and
	 * cannot be — flipping this call's argument still leaves every gate green.
	 */
	private static inline function selfBreakingBraceBody(width: Int, flatDoc: Doc): Bool {
		// A marker a line comment after `->` has decided (`D.DECIDED_ARROW_BREAK`) keeps its break side.
		return width != D.DECIDED_ARROW_BREAK
			&& DocMeasure.firstVisibleTextStartsWith(flatDoc, '{'.code)
			&& DocMeasure.hasForcedBreak(flatDoc)
			&& flatTokenWidthFirstLine(flatDoc) <= 1;
	}

	/**
	 * The column at which an `IfFullLineExceeds(n, _, flatDoc)` fires under render
	 * budget `width` (ω-chain-exact-limit-boundary). A chain probe (`n == width`,
	 * the FAMILY DISCRIMINATOR that also selects the no-pending-space charge) whose
	 * glued tail is genuinely one-line-able measures the TRUE physical line, and the
	 * fork keeps a flush-at-limit line, so it fires at `n + 1` (a plain `>= n`
	 * dot-broke a chain landing exactly on the limit one column early). A tail
	 * carrying a forced hardline (multi-line lambda body, trivia-bearing object
	 * literal) measures a flattened PROXY instead, and the explode-vs-cuddle
	 * decision for those shapes is calibrated to the raw `>= n`
	 * (`HxMethodChainCuddledLinkTest`'s exploded fixtures). The strict probes
	 * (`n == width + 1`) already encode the exceed threshold in `n`.
	 */
	private static inline function fireAtFor(n: Int, width: Int, flatDoc: Doc): Int {
		return n > width || DocMeasure.hasForcedBreak(flatDoc) ? n : n + 1;
	}

	/**
	 * The width of the `OptSpace`s held back after a rest step over `d`: render
	 * accumulates consecutive ones until the next token flushes them.
	 */
	private static inline function heldBackSpace(d: Doc, add: Int, pending: Int): Int {
		return switch d {
			case OptSpace(_), OptSpaceSkipAfterHardline: pending + add;
			case _: add > 0 ? 0 : pending;
		};
	}

	/**
	 * Whether `s` is a gap a pending forward hardline swallows: all blank, not verbatim, and
	 * arriving while an `OptHardlineSkipBeforeHardline` is still pending.
	 *
	 * Such a gap was written for a token meant to follow on the SAME line - the `' '` before
	 * `while` / `else` / `catch` after a `} // c`. That line now ends at the hardline, so the gap
	 * has nothing left to separate: whether the hardline flushes for the follower or an incoming
	 * break absorbs it, the gap goes, the way a pending `OptSpace` does. Flushing on it instead
	 * wrote the newline and then the blank, one space past the statement indent.
	 */
	private static inline function absorbedByPendingHardline(ctx: RenderCtx, s: String, verbatim: Bool): Bool {
		return !verbatim && ctx.pendingHardline >= 0 && trailBlankStart(s) == 0;
	}

	/** What a leaf spelling `s` tagged `tag` leaves as the last byte written: an open the tag names, unless a blank follows it. */
	private static inline function lastEmitOf(s: String, tag: Null<LeafTag>): LastEmit {
		return DelimiterLeaf.leavesOpen(tag, false) && trailBlankStart(s) == s.length ? OpenDelim : Other;
	}

	/**
	 * Whether fill item `f.fillIdx` of the `FillCont` frame `f` packs onto the line at `col`: the per-item decision
	 * `resumeFill` renders and the glued-metadata rest walk (`ungluedRestStep`) predicts by. `restAfter` is the
	 * same-line content after the fill, read only for a rest-probe fill's last item and for a leading-break fill;
	 * `prevWrapped` says the item before this one self-wrapped.
	 *
	 * A verbatim multi-line item (a `#if … #end` token splice) is probed by its FIRST line only, so its head packs
	 * onto the current line as haxe-formatter re-flows it instead of breaking the whole operand for its full flat
	 * width; a splice modelled as real nodes carries a real hardline instead of a `Text`-embedded newline and is read
	 * through `condSpliceFirstLine`. A packed item's tail is the fill's own business, so the `last` half is not consulted.
	 */
	private static function fillItemFits(f: Frame, col: Int, width: Int, restAfter: Int, prevWrapped: Bool): Bool {
		final items: Null<Array<Doc>> = f.fillRest;
		final sep: Null<Doc> = f.fillSep;
		if (items == null || sep == null) return true;
		final idx: Int = f.fillIdx;
		final last: Bool = idx == items.length - 1;
		// A row keeps the item while the row, with what lands after the item on that line, is at most `width`. After
		// a middle item that is the head of the next separator (`,`), which stays on this line whether or not the next
		// item breaks. After the last item it is the fill's tail: the measured rest of the line for a leading-break or
		// rest-probe fill, else the producer's `tailReserve` (a trailing comma and the close delimiter).
		final lastTail: Int = f.fillLineStart >= 0 || f.fillRestProbe ? restAfter : f.fillTailReserve;
		final sepHead: Int = sepWidthBeforeBreak(sep);
		final effTailReserve: Int = last ? lastTail : sepHead;
		// ω-fill-after-collection: a collection item dominates the line it
		// lands on, and its brackets are a structural boundary a reader
		// navigates by. Packing only SOME of the followers onto its tail puts
		// the break at an arbitrary width point instead — `[…], 155,` / `null`
		// rather than `[…],` / `155, null`. So once the previous item was a
		// collection, the rest either ALL fits on its line or ALL moves to the
		// next one. Scoped to the leading-break fill (`fillLineStart >= 0`, the
		// `FillBreakAfterWrap` ctor — the call-argument shape); a plain `Fill`
		// keeps its greedy packing byte-for-byte. The whole tail is measured
		// against the LAST item's reserve — the post-Fill content lands after
		// it, not after the item being probed now.
		final runFit: Int = f.fillLineStart >= 0 ? literalRunFit(f, items, col, width, lastTail, sepHead) : -1;
		if (runFit >= 0) return !prevWrapped && runFit == 1;
		final afterCollection: Bool = f.fillLineStart >= 0
			&& CollectionRun.startsCollection(items[idx - 1])
			&& !fitsFlat(width - col - lastTail, f.indent, CollectionRun.remainingFlat(items, sep, idx));
		if (prevWrapped || afterCollection) return false;
		final next: Doc = Concat([sep, items[idx]]);
		final embedded: EmbeddedLineWidths = embeddedLineWidths(next);
		final embW: Int = embedded.first >= 0 ? embedded.first : embedded.condSpliceFirstLine;
		return embW >= 0 ? embW <= width - col : fitsFlat(width - col - effTailReserve, f.indent, next);
	}

	/**
	 * Decide whether a collapse-candidate expression paren COMMITS to open
	 * for the `CollapsePass` decision list (ω-collapse-commit). `breakDoc` is
	 * the paren's OPEN branch from `IfFullLineExceeds(n, breakDoc, glued)`;
	 * `fullLineCrosses` is the raw full-line-overflow result; `indent` is the
	 * paren's render indent; `n` the line-width threshold.
	 *
	 * The open branch carries a `CollapseProbe` (the consumer's marker). The
	 * gate is operator-class-aware via the probe's payload:
	 *  - `CollapseProbe(HardFlatten(_))` (opAddSub inner) → commit iff
	 *    `fullLineCrosses` (unconditional once the line overflows — the
	 *    opened paren owns its content even past width).
	 *  - `CollapseProbe(plain)` (opBool / ternary inner) → commit iff
	 *    `fullLineCrosses` AND the inner rendered FLAT fits at the paren's
	 *    continuation indent (`indent + flatTokenWidth(inner) < n`). `indent`
	 *    is the paren node's render indent, which the chain's own `Nest`
	 *    already advanced to the continuation level — so the opened inner
	 *    sits at exactly `indent` (no extra `cols`). When the inner can't be
	 *    made a single fitting line, opening the paren does not help.
	 * When `breakDoc` carries no `CollapseProbe` (a non-candidate
	 * `IfFullLineExceeds`, e.g. a chain-emit probe), the raw `fullLineCrosses`
	 * is returned unchanged.
	 */
	private static function collapseParenCommitsOpen(
		breakDoc: Doc, fullLineCrosses: Bool, indent: Int, n: Int, restStack: Array<Frame>
	): Bool {
		final probe: Null<{ inner: Doc, hard: Bool }> = findCollapseProbe(breakDoc);
		return if (probe == null)
			fullLineCrosses
		else if (probe.hard)
			fullLineCrosses && restStackHasTrailingContent(restStack)
		else
			fullLineCrosses && indent + DocMeasure.flatTokenWidth(probe.inner) < n;
	}

	/**
	 * True iff the rest-of-stack (the work items still pending AFTER the
	 * current collapse-candidate paren frame) emits any real same-line content
	 * before the next hardline — "real" meaning a token that is NOT a closing
	 * delimiter (`)` / `]` / `}`), statement / element terminator (`;` / `,`),
	 * or whitespace. Used by `collapseParenCommitsOpen`'s opAddSub branch to
	 * distinguish a paren at the expression TAIL (only `));` / `,` trails →
	 * keep glued) from one with a trailing chain (`) / 2 - X` → open + collapse).
	 *
	 * Stack-iterative left-spine scan over each pending Frame's flat shape;
	 * aborts only at a FORCED hardline (a `\n` `Line` flat-replacement or an
	 * opt-hardline) — a soft `Line` is descended past, because whether it
	 * ultimately breaks is a not-yet-made Group verdict at the paren's render
	 * point (single-pass commit) and the STRUCTURAL "is there a binary
	 * continuation after `)`" question is mode-independent. Returns at the
	 * first real character found.
	 */
	private static function restStackHasTrailingContent(restStack: Array<Frame>): Bool {
		var i: Int = restStack.length - 1;
		while (i >= 0) {
			final f: Frame = restStack[i];
			i--;
			final inner: Array<{ doc: Doc, mode: Mode }> = [{ doc: f.doc, mode: f.mode }];
			while (inner.length > 0) {
				final nd: Null<{ doc: Doc, mode: Mode }> = inner.pop();
				if (nd == null) break;
				final step: Null<Bool> = trailingScanStep(nd, inner);
				if (step != null) return step;
			}
		}
		return false;
	}

	/**
	 * Locate the `CollapseProbe` in a candidate paren's open branch and
	 * report its inner Doc plus whether that inner is a `HardFlatten`
	 * (opAddSub) vs a plain chain (opBool / ternary). Returns null when no
	 * `CollapseProbe` is present (non-candidate node).
	 *
	 * A node already popped is skipped: its subtree was searched in full before
	 * anything pushed ahead of it, so a second visit could only repeat a miss —
	 * and on a nest of shared branches it would repeat it `2^depth` times.
	 */
	private static function findCollapseProbe(d: Doc): Null<{ inner: Doc, hard: Bool }> {
		final stack: Array<Doc> = [d];
		final seen: DocIdentityMap<Bool> = new DocIdentityMap();
		while (stack.length > 0) {
			final node: Doc = (cast stack.pop(): Doc);
			if (seen.exists(node)) continue;
			seen.set(node, true);
			switch node {
				case CollapseProbe(inner):
					final hard: Bool = switch inner {
						case HardFlatten(_): true;
						case _: false;
					};
					return { inner: inner, hard: hard };
				case Nest(_, inner), BreakCommit(_, inner), LeadingBreak(_, inner), Group(inner), GroupWithRestProbe(inner),
					BodyGroup(inner), Flatten(inner), WrapBoundary(inner), HardFlatten(inner), CollapseAddProbe(inner),
					CollapseBoolProbe(inner), CollapseChainProbe(inner), ConditionalMarkerZero(inner), ConditionalMarkerDecrease(inner),
					BreakMark(inner, _):
					stack.push(inner);
				case Concat(items):
					for (it in items) stack.push(it);
				case IfIndentWidthExceeds(_, _, _, fl), IfGluedFirstLineExceeds(_, _, _, fl), IfTrailingCommentOverflows(_, _, _, _, fl):
					// ω-case-sym-linear + ω-glue-width: both `BodyFit` width probes are
					// EXCLUDED from the both-branch descent. Their two branches wrap the
					// SAME body object and differ only in the separator before it, so a
					// walk asking about subtree CONTENT sees one answer either way, while
					// descending both doubles the visited node count per nested probe —
					// 2^depth for nested switches. See the ctor docs in `Doc` for the
					// per-walker branch contract; a walker that is NOT content-only must
					// decide for itself (`WrapList.startsWithHardline` reads the flat side
					// of the glue probe for exactly that reason).
					stack.push(fl);
				case IfBreak(brk, fl), IfWidthExceeds(_, brk, fl), IfFirstLineExceeds(_, brk, fl), IfLineExceeds(_, brk, fl),
					IfResidualLineExceeds(_, brk, fl), IfFullLineExceeds(_, brk, fl), IfNaturalFirstLineExceeds(_, brk, fl),
					IfNaturalFirstLineExceedsWithRest(_, brk, fl), IfNaturalFirstLineFitsOpenDelim(_, brk, fl),
					IfArrowContinuationFits(_, _, _, brk, fl), IfArrowContinuationFitsWithRest(_, _, _, brk, fl):
					stack.push(brk);
					stack.push(fl);
				case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _):
					for (it in items) stack.push(it);
					stack.push(sep);
				case Empty, Text(_), Line(_), OptSpace(_), OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline,
					OptSpaceSkipAfterHardline:
			}
		}
		return null;
	}

	/**
		Collapses runs of consecutive `lineEnd` sequences down to
		`maxBlanks + 1` line-end occurrences — i.e. at most `maxBlanks`
		blank lines between any two non-empty lines. Drives the haxe-
		formatter `emptyLines.maxAnywhereInFile` knob (fed through
		`WriteOptions.maxConsecutiveBlanks`). With `maxBlanks = 0` the
		output has no blank lines at all; `maxBlanks = 1` allows one
		blank line at most, etc. Single-character `lineEnd` ("\n", "\r")
		and multi-character ("\r\n") are both handled.

		`textLineEnds` carries the buffer offsets of every `lineEnd` the output owes
		to CONTENT rather than to layout — the interior of a multi-line string
		literal, of a block comment the normalizer hands over whole, and (below) of
		one the normalizer re-indents line by line. Those are program bytes, not
		layout, so they are never counted into a run and never dropped: without them
		this scan reads the flattened buffer with no idea which newline it is looking
		at, and shortens a string literal's VALUE under the compiled default.

		A blank line inside a GUTTER-LESS multi-line block comment reaches the same
		array from the other end. Those lines get re-indented, so
		`BlockCommentNormalizer` cannot hand the writer one `Text` holding the whole
		body — it hands one `Text` PER LINE joined by hardlines, and a blank interior
		line is an EMPTY `Text` that emits nothing at all. Those hardlines carry
		`Doc.Line`'s own `verbatim` flag, set by `D.verbatim` over the comment's
		whole Doc, so `emitLine` records them here too and the walk below treats them
		exactly as it treats a literal's newline.

		A DOC comment is no exception. Its blank lines are safe only when the author
		put the ` * ` gutter on them; a genuinely empty interior line inside a `/**`
		block reaches `javadocBytePreserveDoc`, which emits the same empty `Text`
		between two breaks, and without the flag a low cap eats them.

		The mark is on the LEAF, never on a region, and that is what stops the cap
		UNDER-applying at a comment boundary. The breaks between two adjacent
		comments, and the one before the code under a comment, belong to the
		enclosing writer's Doc — never inside the subtree `D.verbatim` walks — so
		they stay layout and stay cappable. A positional rule ("the run sits between
		two verbatim `Text`s") cannot tell those apart and would protect them too.

		A blank ROW is not always an EMPTY one. Under
		`WriteOptions.trailingWhitespace` the renderer writes the block's indent
		before every line end, so a run of blank rows reads as line-end, indent,
		line-end, indent, … — the walk below skips that indent, and a capped run
		keeps the indent of the rows it keeps. Without the skip the two knobs were
		silently mutually exclusive: with `trailingWhitespace` on, the scan matched no
		run at all and `maxAnywhereInFile` did nothing at any value.

		Pre-condition: `maxBlanks >= 0`; the caller guards `< 0` for
		unbounded (no-cap) mode.
	**/
	private static function capConsecutiveBlanks(s: String, lineEnd: String, maxBlanks: Int, textLineEnds: Array<Int>): String {
		final leLen: Int = lineEnd.length;
		if (leLen == 0) return s;
		final buf: StringBuf = new StringBuf();
		final n: Int = s.length;
		final contentEnds: Int = textLineEnds.length;
		// Monotone cursor into `textLineEnds`: every offset asked about here is >=
		// the previous one (`runEnd` only grows, and `i` jumps to `runEnd`), so one
		// forward walk answers all of them and the scan stays O(n).
		var t: Int = 0;
		var i: Int = 0;
		var segStart: Int = 0;
		while (i < n) {
			while (t < contentEnds && textLineEnds[t] < i) t++;
			if (startsWithAt(s, i, lineEnd) && (t >= contentEnds || textLineEnds[t] != i)) {
				if (i > segStart) buf.addSub(s, segStart, i - segStart);
				var runEnd: Int = i + leLen;
				// End offset of the (maxBlanks + 1)-th line end in this run, i.e. the
				// last byte the cap keeps; -1 until the run is that long.
				var keepEnd: Int = maxBlanks == 0 ? runEnd : -1;
				var ends: Int = 1;
				while (true) {
					// A blank ROW is not always an empty one: under
					// `trailingWhitespace` the renderer writes the block's indent
					// before each line end, so the run reads `\n<indent>\n<indent>…`.
					// Skipping that indent is what lets the cap see those rows at all
					// — without it the scan matched no run and the knob was a silent
					// no-op whenever `trailingWhitespace` was on.
					final probe: Int = blankRunEnd(s, runEnd);
					if (probe + leLen > n || !startsWithAt(s, probe, lineEnd)) break;
					while (t < contentEnds && textLineEnds[t] < probe) t++;
					// A content newline TERMINATES the run rather than extending it:
					// the run so far is layout and may be capped, the content byte and
					// any indent before it are copied through by the `else` arm below.
					if (t < contentEnds && textLineEnds[t] == probe) break;
					runEnd = probe + leLen;
					ends++;
					if (ends == maxBlanks + 1) keepEnd = runEnd;
				}
				buf.addSub(s, i, (keepEnd >= 0 ? keepEnd : runEnd) - i);
				i = runEnd;
				segStart = i;
			} else {
				i++;
			}
		}
		if (segStart < n) buf.addSub(s, segStart, n - segStart);
		return buf.toString();
	}

	/**
		Returns true iff `s` contains `needle` starting at index `at`.
		Helper for `capConsecutiveBlanks` lineEnd-run detection — operates
		on code-unit boundaries (works for both single-char `\n` / `\r`
		and multi-char `\r\n` line-ends, since the needle is matched
		verbatim).
	**/
	private static function startsWithAt(s: String, at: Int, needle: String): Bool {
		final needleLen: Int = needle.length;
		if (at + needleLen > s.length) return false;
		for (k in 0...needleLen) if (s.fastCodeAt(at + k) != needle.fastCodeAt(k)) return false;
		return true;
	}

	/**
	 * Returns `true` if rendering `d` in flat mode at the given indent fits
	 * `remaining` columns. Used to choose between flat and broken layout for a
	 * `Group` / `BodyGroup`.
	 *
	 * "Fits" is per PHYSICAL line, which for all but one shape is the same as
	 * "consumes at most `remaining` columns in total": only a VERBATIM
	 * multi-line token (`embeddedLineWidths`) puts more than one line into a
	 * flat rendering, and there the test is that the line the token opens on
	 * and the line it closes on each fit. Its interior lines are emitted byte
	 * for byte in either layout, so no caller's break can shorten them and
	 * none is measured.
	 */
	private static function fitsFlat(remaining: Int, indent: Int, d: Doc): Bool {
		if (remaining < 0) return false;
		// omega-verbatim-firstline: `d`'s flat projection reaches an embedded
		// `\n` inside a `Text` leaf before any break point -- a VERBATIM
		// multi-line token (a raw multi-line string literal, a `#if … #end`
		// token splice) whose interior lines are emitted byte-for-byte in
		// either layout. Its SUMMED width is not a line width, so the standard
		// budget walk refuses a token whose every physical line fits, and the
		// break it falls back to shortens nothing it measured. The two lines a
		// layout around the token still owns are the one it opens on and the
		// one it closes on -- both must fit.
		// Either width being -1 falls THROUGH to the standard walk, which is
		// the answer that stays correct: `first` of -1 means no embedded
		// newline at all, and `last` of -1 means a real hardline follows the
		// token -- content this measure cannot place, and content the walk
		// refuses outright (`fitsFlatStep` reports a hardline as `broke`).
		// Committing such a doc to flat would emit its hardlines unindented.
		final embedded: EmbeddedLineWidths = embeddedLineWidths(d);
		if (embedded.first >= 0 && embedded.last >= 0) return embedded.first <= remaining && embedded.last <= remaining;
		final local: Array<Frame> = [new Frame(indent, MFlat, d)];
		var budget: Int = remaining;

		while (local.length > 0 && budget >= 0) {
			final f: Null<Frame> = local.pop();
			if (f == null) break;
			final step: { spend: Int, broke: Bool } = fitsFlatStep(f, local);
			if (step.broke) {
				budget = -1;
				break;
			}
			budget -= step.spend;
		}

		return budget >= 0;
	}

	/**
	 * First-line variant of `DocMeasure.flatTokenWidth`. Walks the same flat-shape
	 * tree but caps the measurement at the first forced hardline
	 * (`Line('\n')` or `OptHardline`): the running total at that point is
	 * returned and the rest of the tree is ignored. TWO render arms read it:
	 * the `IfFirstLineExceeds` probe, to answer "would the first rendered line
	 * of `flatDoc` exceed `n` columns from the current pen?", and
	 * `selfBreakingBraceBody`, the `IfResidualLineExceeds` arrow-body guard,
	 * whose `<= 1` threshold this same charging answer feeds — see the bullet
	 * on that threshold further up this file.
	 *
	 * Departure from `DocMeasure.flatTokenWidth`: forced hardlines abort the
	 * walk instead of contributing zero width. `Group` descends as usual; a
	 * forced hardline anywhere in its inner aborts the first-line walk because
	 * such a Group must commit to break mode. A COMMITTED `BodyGroup` — one whose
	 * own first line already carries a forced hardline — is charged its first-line
	 * prefix and ENDS the walk (`bgPrefix == true`), the same answer
	 * `restNodeWidth` gives: `fitsFlat` can never answer flat for such a group, so
	 * render is guaranteed to break it and its leading ` {` really does land on
	 * this line. A BodyGroup with no forced hardline of its own stays deferred —
	 * its flat/break is genuinely decided later, at the live column.
	 *
	 * THE FAMILY ANSWERS ONE QUESTION — what does a `BodyGroup` put on the CURRENT
	 * line. `WrapList.flatLength` descends it, which is "can this be one line at
	 * all", a different question. `naturalWidthStructural` resolves it by its own
	 * fit at the running column, the same thing render does. Under
	 * `bgPrefix == true` this walker and `restNodeWidth` (`bgDescend == false`)
	 * apply the same POLICY — charge the prefix, end the line. Their
	 * committedness TEST still differs: the classifier's own probe passes
	 * `false` (next paragraph).
	 *
	 * `bgPrefix == false` is NOT a second question — do not read the flag as one.
	 * It is this same question answered LESS accurately: it lets a nested
	 * `BodyGroup` that is itself committed pass as zero width without ending the
	 * line, when render really does land that group's ` {` here. Two callers take
	 * it: `sepWidthBeforeBreak` (a Fill separator — the flag is inert there)
	 * and — the one that matters — `restNodeWidth`'s own
	 * committed-vs-movable classifier, which calls this walker to decide whether a
	 * BodyGroup is committed at all. Charging there makes a body read as committed
	 * whenever a nested COMMITTED body sits on its first line:
	 * `for (x in xs) if (c) { … }` charges the whole `if (c) {` header to the
	 * rest-of-stack lookahead, and the cond-wrap consumers downstream of it wrap
	 * the for-header.
	 *
	 * That cost is CALIBRATION debt, not a second question, and it belongs to the
	 * REST-STACK consumers — `flatTokenWidthOfRestStack`'s readers (the chain probe,
	 * `GroupWithRestProbe`, the Fill rest probes, `IfLineExceeds`,
	 * `IfNaturalFirstLineExceedsWithRest`), the only ones that reach this
	 * classifier. NOT `IfFirstLineExceeds`, which does not read the rest stack at
	 * all and is the consumer that was moved onto the charging answer: the
	 * recalibration verdict holds for the rest-stack readers alone, and the
	 * disagreement is confined to them. Charging in BOTH walkers reformats more
	 * files than it closes, several of them to a worse shape; charging the prefix
	 * WITHOUT ending the line is free and closes nothing.
	 *
	 * What the committed-prefix answer DID close: fork files that needed two writer
	 * rewrites and now settle on their pass-1 shape, at the cost of reformatting
	 * calls and ternaries here whose collection argument now GLUES instead of the
	 * head opening — the shape `WrapFlatSourceFixedPointTest` already pins as the
	 * correct fixed point for the same construct. The two-rewrite cases that remain
	 * are not `BodyGroup` questions, and charging in both walkers closes none of
	 * them either.
	 *
	 * Stack-based walk — items pushed in reverse so pop order matches
	 * left-to-right traversal. The `aborted` flag short-circuits
	 * remaining work once a hardline is seen.
	 */
	private static function flatTokenWidthFirstLine(d: Doc): Int {
		return flatTokenWidthFirstLineWithBreak(d, true).width;
	}

	/**
	 * Width of a `Fill` separator's content that survives on the CURRENT
	 * rendered line when the separator BREAKS — i.e. up to (not including) its
	 * first `Line` (soft OR hard). A broken soft `Line` drops its flat space,
	 * so a `,`-then-soft-space separator (commaPolicy:after) contributes only
	 * the leading `,`. `flatTokenWidthFirstLine` counts a soft `Line`'s space
	 * (it stops only at a HARD line), over-reporting the on-line separator
	 * width by one; the rest-stack lookahead — which is entered only from a
	 * FillCont frame already committed to break mode — needs the broken width.
	 */
	private static function sepWidthBeforeBreak(d: Doc): Int {
		final stack: Array<Doc> = [d];
		var total: Int = 0;
		var aborted: Bool = false;
		while (stack.length > 0 && !aborted) {
			final node: Null<Doc> = stack.pop();
			if (node == null) break;
			switch (node) {
				case Line(_):
					aborted = true;
				case _:
					final step: { add: Int, aborted: Bool } = flatFirstLineStep(node, stack, false);
					total += step.add;
					aborted = step.aborted;
			}
		}
		return total;
	}

	/**
	 * Flat width of `d`'s first physical line (up to but excluding its first
	 * hardline), paired with `broke` = whether such a hardline was reached
	 * (`false` means the walk drained with no hardline — the content is fully
	 * inline). `bgPrefix` selects what a NESTED `BodyGroup` contributes: `false`
	 * defers every one of them (zero width, no line end), `true` charges a
	 * COMMITTED one its own first-line prefix and ends the line. Under either, a
	 * directly cuddled block body reports just its leading ` {` prefix with
	 * `broke = true` while an inline body reports its whole first line with
	 * `broke = false` — the distinction the rest-probe uses to count a
	 * signature's trailing block brace without pulling an inline for/while body
	 * onto the header line. Which caller passes which, and why the two answers
	 * are ONE question and not two, is on `flatTokenWidthFirstLine` — the
	 * width-only projection of this under `bgPrefix == true`.
	 */
	private static function flatTokenWidthFirstLineWithBreak(d: Doc, bgPrefix: Bool): { width: Int, broke: Bool } {
		final stack: Array<Doc> = [d];
		var total: Int = 0;
		var broke: Bool = false;
		while (stack.length > 0 && !broke) {
			final node: Null<Doc> = stack.pop();
			if (node == null) break;
			final step: { add: Int, aborted: Bool } = flatFirstLineStep(node, stack, bgPrefix);
			total += step.add;
			broke = step.aborted;
		}
		return { width: total, broke: broke };
	}

	/**
	 * Natural-shape first-line measurer (ω-natural-first-line). Walks `d`
	 * resolving each inner `Group`/`BodyGroup`/`GroupWithRestProbe` by its
	 * OWN `fitsFlat` decision (the real flat/break choice the renderer
	 * would make at the running column), and returns the absolute column
	 * the FIRST physical line reaches — everything up to (not including)
	 * the first naturally-produced hardline.
	 *
	 * Differs from `flatTokenWidthFirstLine`, which descends every Group
	 * flat: here a Group that does NOT fit at the running column commits
	 * to break, its first inner soft `Line` renders as a hardline, and
	 * first-line accumulation stops there. A Group that fits stays flat
	 * and contributes its full flat width to the running line.
	 *
	 * "Naturally-produced hardline" also covers a newline a VERBATIM
	 * multi-line token carries INSIDE a `Text` leaf (a raw multi-line
	 * string literal, a `#if ... #end` token-splice raw): those bytes are
	 * emitted as-is, so the first physical line genuinely ends there and
	 * `naturalWidthStep` stops the walk on it. The flat-projection
	 * statement of the same rule is `embeddedLineWidths`.
	 *
	 * `BodyGroup` is NOT deferred here — `naturalWidthStructural` routes it
	 * through `pushNaturalGroup` exactly like a `Group`, resolving it by its own
	 * fit at the running column, because deferring it would under-measure a RHS
	 * whose own body breaks and hide the overflow from the parent `=`-probe. That
	 * makes this the MOST accurate of the family's answers to "what does a
	 * `BodyGroup` put on the current line", and `flatFirstLineStep`'s
	 * unconditional defer the least; `flatTokenWidthFirstLine`'s doc carries the
	 * verdict and what agreement would cost. (This paragraph used to claim the
	 * opposite — "DEFERRED... Departure 2, mirrors `fitsFlat` /
	 * `flatTokenWidthFirstLine`" — contradicting the arm directly below it.)
	 *
	 * `startCol` is folded into the accumulator so each per-Group
	 * `fitsFlat(width - col, ...)` budget uses the live running column —
	 * the same Group fits or breaks depending on where on the line it
	 * starts. The return value already includes `startCol`; the
	 * `IfNaturalFirstLineExceeds` render arm therefore compares the raw
	 * result against `n` (NOT `col + result`).
	 *
	 * Pure stack walk: allocates its own work-stack + `col`/`aborted`
	 * locals, reads only its args, mutates no render state (invariant #1).
	 *
	 * Used exclusively by the `IfNaturalFirstLineExceeds` render arm.
	 * `trailWidth` — flat width of the content that will ride the SAME rendered
	 * line after `d` (the statement's own `;`, a closing `)`, …). It lives in the
	 * enclosing render stack, so this walk cannot discover it; the caller reads it
	 * off that stack and passes it in. Only the rest-aware `GroupWithRestProbe`
	 * arm consumes it, so `0` (the default) keeps every other caller byte-inert.
	 */
	private static function naturalFirstLineWidth(
		d: Doc, startCol: Int, indent: Int, width: Int, resolveOpenDelim: Bool = false, trailWidth: Int = 0
	): Int {
		return naturalFirstLine(d, startCol, indent, width, resolveOpenDelim, trailWidth).col;
	}

	/**
	 * The column `d`'s natural render ends at when that render is ONE physical line,
	 * or -1 when the walk met a break first. Same walk as `naturalFirstLineWidth`,
	 * read for the other half of its answer: whether the first line was also the
	 * last. Consumed by the `IfTrailingCommentOverflows` render arm, which moves a
	 * trailing comment only off a line the code alone would have kept to itself.
	 */
	private static function naturalSingleLineEnd(d: Doc, startCol: Int, indent: Int, width: Int): Int {
		final walk: { col: Int, aborted: Bool } = naturalFirstLine(d, startCol, indent, width, false, 0);
		return walk.aborted ? -1 : walk.col;
	}

	/**
	 * `naturalFirstLineWidth`'s walk, returning both its end column and whether it
	 * stopped at a break (`aborted`) rather than at the end of `d`.
	 */
	private static function naturalFirstLine(
		d: Doc, startCol: Int, indent: Int, width: Int, resolveOpenDelim: Bool, trailWidth: Int
	): { col: Int, aborted: Bool } {
		var col: Int = startCol;
		var aborted: Bool = false;
		// Work items carry their own indent + mode + forceFlat — a faithful
		// mirror of `render`'s Frame fields (mode + forceFlat are independent:
		// MFlat means "a parent Group committed flat"; forceFlat means "inside
		// a `Flatten` region, suppress every Group's own fit decision"). A
		// `WrapBoundary` inside a `Flatten` resets forceFlat (mode preserved)
		// so a nested wrap-cascade's Group re-evaluates `fitsFlat` and may
		// break — exactly as the renderer does.
		final stack: Array<{
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		}> = [{
			doc: d,
			indent: indent,
			mode: MBreak,
			forceFlat: false
		}];
		while (stack.length > 0 && !aborted) {
			final node: Null<{
				doc: Doc,
				indent: Int,
				mode: Mode,
				forceFlat: Bool
			}> = stack.pop();
			if (node == null) break;
			final step: { add: Int, aborted: Bool } = naturalWidthStep(node, stack, width, col, resolveOpenDelim, trailWidth);
			col += step.add;
			aborted = step.aborted;
		}
		return { col: col, aborted: aborted };
	}

	/**
	 * Natural-shape first-line END-DELIMITER probe (ω-cond-paren-glued,
	 * increment-4). Walks `d` exactly like `naturalFirstLineWidth` —
	 * resolving each inner `Group`/`BodyGroup`/`GroupWithRestProbe` by its
	 * OWN `fitsFlat` decision at the running column — and returns whether the
	 * LAST non-whitespace character emitted on the FIRST physical line is an
	 * open delimiter (`(`/`[`/`{` or an arrow `->`).
	 *
	 * Returns `true` ("glue is OK") when EITHER (a) the whole cond fit on the
	 * first line with NO inner break (the walk never hit a hardline — a short
	 * cond like `shortCond` stays flat), OR (b) an inner break DID happen and
	 * the last char before it is an open delimiter (`(`/`[`/`{` or arrow `->`)
	 * — the inner construct LEADING-broke right after it (`if (!list.exists(`
	 * then `\n`), so the cond prefix sits on the open line and the cond paren
	 * stays glued. Returns `false` when an inner break happened on packed args
	 * / an operand (the inner construct fillLine-packed, or the cond's own
	 * chain operator breaks) — `emitCondition` then opens the cond paren.
	 *
	 * Pure stack walk: own work-stack + locals, reads only its args, mutates
	 * no render state (invariant #1). Structure mirrors `naturalFirstLineWidth`
	 * minus the width accumulation; only the last-emitted-char class is kept.
	 */
	private static function naturalFirstLineGluable(d: Doc, startCol: Int, indent: Int, width: Int): Bool {
		var col: Int = startCol;
		var aborted: Bool = false;
		var lastOpenDelim: Bool = false;
		final stack: Array<{
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		}> = [{
			doc: d,
			indent: indent,
			mode: MBreak,
			forceFlat: false
		}];
		while (stack.length > 0 && !aborted) {
			final node: Null<{
				doc: Doc,
				indent: Int,
				mode: Mode,
				forceFlat: Bool
			}> = stack.pop();
			if (node == null) break;
			final step: { add: Int, aborted: Bool, delim: Null<Bool> } = naturalGluableStep(node, stack, width, col);
			col += step.add;
			aborted = step.aborted;
			if (step.delim != null) lastOpenDelim = step.delim;
		}
		// Glue is OK when the cond fit flat with no inner break (a short cond
		// stays glued), OR an inner break happened right after an open delimiter
		// (the inner construct leading-broke, cond prefix on the open line).
		return !aborted || lastOpenDelim;
	}

	/**
	 * Sums the flat-mode token width of every frame currently on the
	 * rendering stack, walking from top (next to emit) downward, until
	 * a forced hardline is encountered. Hardline detection is mode-aware:
	 * a frame in `MBreak` treats every `Line(_)` as a hardline (the
	 * renderer would emit `\n + indent`); a frame in `MFlat` treats only
	 * `Line(flat)` whose `flat` starts with `\n` (and `OptHardline` /
	 * `OptHardlineSkipAtOpenDelim`) as hardlines. Once a hardline is
	 * hit, the running total is returned and the rest of the stack is
	 * ignored — the lookahead never crosses a line boundary.
	 *
	 * The rest-aware probes (`IfLineExceeds`, `IfFullLineExceeds`, `GroupWithRestProbe`, the
	 * rest-aware natural and fill probes) use it to answer "would the rendered current line,
	 * including everything after this primitive, reach `n` columns?" (slice ω-iflineexceeds-infra).
	 *
	 * Departures from `DocMeasure.flatTokenWidth`:
	 *  - frames carry a mode (the mode they were pushed with) so MBreak
	 *    `Line` aborts immediately;
	 *  - nested `Group` content is descended in `MFlat` (static walk
	 *    can't predict the runtime Group decision; flat-side measurement
	 *    matches the cascade rule semantic "if everything stayed flat,
	 *    would the line exceed?"); - `BodyGroup` is NOT deferred here, unlike `fitsFlat`: this walk goes
	 *    through `restNodeWidth` with `bgDescend == false`, which charges a
	 *    COMMITTED group its own first-line prefix and ends the walk on it. A
	 *    group with no forced hardline of its own is still deferred. (The doc
	 *    this bullet used to carry — "deferred, same Departure 2 as `fitsFlat`"
	 *    — was wrong about its own function; see `flatTokenWidthFirstLine`'s doc
	 *    for which of the two answers is right and what agreement costs.)
	 *
	 * With `sibling` (the `IfFullLineExceeds` arm only) each node goes through `siblingRestStep`
	 * first, which ends the walk where a later construct on the line will break by itself.
	 *
	 * Stack-based walk over a `(doc, mode)` pair list — items pushed in
	 * reverse so pop order matches left-to-right traversal of each
	 * frame's subtree.
	 */
	private static function flatTokenWidthOfRestStack(stack: Array<Frame>, ?sibling: RestSibling): Int {
		var total: Int = 0;
		var aborted: Bool = false;
		// Width of an `OptSpace` just measured and not yet followed by text: render
		// holds it back from the pen column until the next token, and a plain
		// `Group` decides its fit without it.
		var pending: Int = 0;
		// Whether `penCol` is still the column render will be at: true while
		// everything measured so far renders as measured (`rendersAsMeasured` for
		// the asker's own content, `keepsColumnExact` for each rest node).
		var exact: Bool = sibling != null && sibling.exactCol;
		final groupAsker: Bool = sibling != null && sibling.groupAsker;
		// What the routes the walk did not take add to the line (`recordRoute`).
		final routes: RestRoutes = {
			onPath: true,
			altLine: 0,
			surplus: 0,
			endedByPrediction: false,
			suspendedAbove: []
		};
		var i: Int = stack.length - 1;
		while (i >= 0 && !aborted) {
			final f: Frame = stack[i];
			i--;
			if (f.fillRest != null) {
				// FillCont frame: a `Doc.Fill` resumption point. In MBreak
				// mode (always — FillCont is constructed only for the
				// per-item path), the next emission likely starts with a
				// hardline at the Fill's indent. Treat as a hardline
				// boundary so the lookahead never crosses a Fill
				// continuation.
				//
				// EXCEPTION — the Fill's pending SEPARATOR still lands on the
				// CURRENT rendered line (a trailing `,` under
				// commaPolicy:after) before that next-item hardline. A chain /
				// ternary element rendered INSIDE this Fill (a call argument
				// that is itself a `?:` / `+` construct) would otherwise stop
				// here at `rest = 0` and under-measure its physical line by the
				// separator width — the fork counts the trailing comma in the
				// element's line length. Add only the separator's FIRST-LINE
				// width (up to its own hardline: the comma, not the break),
				// then abort at the Fill boundary as before.
				if (f.fillSep != null) total += sepWidthBeforeBreak(f.fillSep);
				aborted = true;
				continue;
			}
			// A force-flat frame renders every probe in it on its flat side, so none
			// of them is a break point.
			final frameSibling: Null<RestSibling> = f.forceFlat ? null : sibling;
			// For the same reason it keeps the column whenever that flat side
			// renders as measured — the tail of a flat anon type an asker nested
			// in it is reached through such frames.
			if (f.forceFlat && !rendersAsMeasured(Flatten(f.doc), groupAsker)) exact = false;
			routes.suspendedAbove.resize(0);
			final inner: Array<{ doc: Doc, mode: Mode }> = [{ doc: f.doc, mode: f.mode }];
			while (!aborted) {
				final node: Null<{ doc: Doc, mode: Mode }> = inner.pop();
				if (node == null) break;
				final height: Int = inner.length;
				final predicts: Bool = predictsAt(routes, height);
				final predicted: Null<{ add: Int, aborted: Bool }> = frameSibling == null
					? null
					: siblingRestStep(
						node, inner, frameSibling, exact && predicts ? frameSibling.col + total - pending : -1, frameSibling.col + total,
						predicts
					);
				final step: { add: Int, aborted: Bool } = predicted ?? restNodeWidth(node, inner, false);
				if (predicted == null) recordRoute(routes, node, exact, total, height);
				exact = exact && keepsColumnExact(node.doc, predicted != null, groupAsker);
				total += step.add;
				aborted = step.aborted;
				if (aborted && predicted != null) routes.endedByPrediction = true;
				pending = heldBackSpace(node.doc, step.add, pending);
			}
		}
		return restLineWidth(total, routes);
	}

	/**
	 * The width `flatTokenWidthOfRestStack` answers from its walked `total`: that total, or — where a sibling's prediction
	 * ended the walk — the wider of that total with what the routes it left add (`surplus`) and the line the alternative
	 * route ends on (`altLine`).
	 */
	private static function restLineWidth(total: Int, routes: RestRoutes): Int {
		return if (!routes.endedByPrediction)
			total
		else if (total + routes.surplus > routes.altLine)
			total + routes.surplus
		else
			routes.altLine;
	}

	/**
	 * One step of `restStackHasTrailingContent`'s inner-doc scan. Pushes any
	 * structural children onto `inner` for continued scanning. Returns `null`
	 * to keep scanning, `true` when a non-trivial trailing token was found,
	 * `false` when a hardline boundary terminates the scan.
	 */
	private static function trailingScanStep(nd: { doc: Doc, mode: Mode }, inner: Array<{ doc: Doc, mode: Mode }>): Null<Bool> {
		switch nd.doc {
			case Empty, OptSpace(_), OptSpaceSkipAfterHardline:
				return null;
			case Text(s):
				return textHasTrailingContent(s) ? true : null;
			case Line(flat):
				// Only a FORCED hardline (`\n` flat-replacement) terminates
				// the trailing-content scan — a soft `Line` is mode-decided
				// by an enclosing Group whose break verdict is NOT yet made
				// at the paren's render point (single-pass commit). Whether
				// the trailing chain (`/ 2 - X`) ultimately rides the close
				// line or wraps is irrelevant to the STRUCTURAL question the
				// fork's `collapseChainBreaksAfter` asks: "is there a binary
				// continuation after the close `)` at all". So descend PAST a
				// soft Line and keep scanning for a real token.
				return D.isHardline(flat) ? false : null;
			case OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline:
				return false;
			case Nest(_, innerDoc), BreakCommit(_, innerDoc), LeadingBreak(_, innerDoc):
				inner.push({ doc: innerDoc, mode: nd.mode });
				return null;
			case Concat(items):
				var k: Int = items.length;
				while (--k >= 0) inner.push({ doc: items[k], mode: nd.mode });
				return null;
			case Group(innerDoc), BodyGroup(innerDoc), GroupWithRestProbe(innerDoc):
				inner.push({ doc: innerDoc, mode: MFlat });
				return null;
			case IfBreak(_, fl), IfWidthExceeds(_, _, fl), IfFirstLineExceeds(_, _, fl), IfLineExceeds(_, _, fl),
				IfResidualLineExceeds(_, _, fl), IfFullLineExceeds(_, _, fl), IfNaturalFirstLineExceeds(_, _, fl),
				IfNaturalFirstLineExceedsWithRest(_, _, fl), IfNaturalFirstLineFitsOpenDelim(_, _, fl),
				IfArrowContinuationFits(_, _, _, _, fl), IfArrowContinuationFitsWithRest(_, _, _, _, fl), IfIndentWidthExceeds(_, _, _, fl),
				IfGluedFirstLineExceeds(_, _, _, fl), IfTrailingCommentOverflows(_, _, _, _, fl):
				inner.push({ doc: fl, mode: MFlat });
				return null;
			case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _):
				var k: Int = items.length;
				while (k > 0) {
					k--;
					inner.push({ doc: items[k], mode: MFlat });
					if (k > 0) inner.push({ doc: sep, mode: MFlat });
				}
				return null;
			case Flatten(innerDoc), WrapBoundary(innerDoc), HardFlatten(innerDoc), CollapseProbe(innerDoc), CollapseAddProbe(innerDoc),
				CollapseBoolProbe(innerDoc), CollapseChainProbe(innerDoc), BreakMark(innerDoc, _):
				inner.push({ doc: innerDoc, mode: nd.mode });
				return null;
			case ConditionalMarkerZero(innerDoc):
				// ω-cond-indent-policy FixedZero: render-time marker,
				// transparent to the trailing-content scan — descend `inner`.
				inner.push({ doc: innerDoc, mode: nd.mode });
				return null;
			case ConditionalMarkerDecrease(innerDoc):
				// ω-cond-indent-policy AlignedDecrease: render-time marker,
				// transparent to the trailing-content scan — descend `inner`.
				inner.push({ doc: innerDoc, mode: nd.mode });
				return null;
		}
	}

	/**
	 * `true` when `s` contains any character that counts as trailing content
	 * after a close `)` — i.e. a non-whitespace char other than a closing
	 * delimiter / `;` / `,`.
	 */
	private static function textHasTrailingContent(s: String): Bool {
		for (ci in 0...s.length) {
			final c: Int = s.fastCodeAt(ci);
			if (c == ' '.code || c == '\t'.code) continue;
			if (c == ')'.code || c == ']'.code || c == '}'.code || c == ';'.code || c == ','.code) continue;
			return true;
		}
		return false;
	}

	/**
	 * One step of `flatTokenWidthFirstLine`'s walk. Pushes structural children
	 * onto `stack`. Returns the flat width contributed by `node` and whether
	 * the first line is terminated (a hardline was reached).
	 */
	private static function flatFirstLineStep(node: Doc, stack: Array<Doc>, bgPrefix: Bool): { add: Int, aborted: Bool } {
		switch (node) {
			case Empty:
				return { add: 0, aborted: false };
			case BodyGroup(innerDoc):
				if (!bgPrefix) return { add: 0, aborted: false };
				final prefix: { width: Int, broke: Bool } = flatTokenWidthFirstLineWithBreak(innerDoc, true);
				return prefix.broke ? { add: prefix.width, aborted: true } : { add: 0, aborted: false };
			case OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline:
				return { add: 0, aborted: true };
			case Text(s):
				return { add: s.length, aborted: false };
			case OptSpace(s):
				return { add: s.length, aborted: false };
			case OptSpaceSkipAfterHardline:
				return { add: 1, aborted: false };
			case Line(flat):
				if (D.isHardline(flat)) return { add: 0, aborted: true };
				return { add: flat.length, aborted: false };
			case Concat(items):
				var i: Int = items.length;
				while (--i >= 0) stack.push(items[i]);
				return { add: 0, aborted: false };
			case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _):
				DocMeasure.pushFillReversed(stack, items, sep);
				return { add: 0, aborted: false };
			case Nest(_, inner), BreakCommit(_, inner), LeadingBreak(_, inner), Group(inner), GroupWithRestProbe(inner), IfBreak(_, inner),
				IfWidthExceeds(_, _, inner), IfFirstLineExceeds(_, _, inner), IfLineExceeds(_, _, inner),
				IfResidualLineExceeds(_, _, inner), IfFullLineExceeds(_, _, inner), IfNaturalFirstLineExceeds(_, _, inner),
				IfNaturalFirstLineExceedsWithRest(_, _, inner), IfNaturalFirstLineFitsOpenDelim(_, _, inner),
				IfArrowContinuationFits(_, _, _, _, inner), IfArrowContinuationFitsWithRest(_, _, _, _, inner),
				IfIndentWidthExceeds(_, _, _, inner), IfGluedFirstLineExceeds(_, _, _, inner),
				IfTrailingCommentOverflows(_, _, _, _, inner), Flatten(inner), WrapBoundary(inner), HardFlatten(inner),
				CollapseProbe(inner), CollapseAddProbe(inner), CollapseBoolProbe(inner), CollapseChainProbe(inner),
				ConditionalMarkerZero(inner), ConditionalMarkerDecrease(inner), BreakMark(inner, _):
				// Single-child transparent descend: structural wrappers (Nest /
				// Group), the flat side of every render-time `If*` probe, the
				// force-flat markers, and the cond-indent markers all contribute
				// no width of their own to the static first-line walk — descend
				// into the one inner doc.
				stack.push(inner);
				return { add: 0, aborted: false };
		}
	}

	/**
	 * One step of `fitsFlat`'s flat-width measurement. Pushes structural
	 * children (as `MFlat` frames) onto `local`. Returns the budget to spend
	 * for `f.doc` and whether the frame forces a non-flat verdict (a hardline,
	 * which can never flatten).
	 */
	private static function fitsFlatStep(f: Frame, local: Array<Frame>): { spend: Int, broke: Bool } {
		switch (f.doc) {
			case Empty:
				// nothing
				return { spend: 0, broke: false };
			case BodyGroup(_):
				// Defer nested BodyGroups out of the parent's flat
				// measurement: a child BodyGroup decides its own
				// flat/break independently when the renderer reaches
				// it, so its content must not contribute to the parent
				// Group's fit budget. This is what lets
				// `bodyPolicyWrap`'s chained FitLines (e.g.
				// `forBody=fitLine + ifBody=fitLine`) keep the outer
				// body inline while the inner body breaks — and lets
				// `triviaBlockStarExpr`'s BG-wrapped block bodies sit
				// inside a call arg without forcing the call's parens
				// onto separate lines (ω-break-group).
				return { spend: 0, broke: false };
			case Text(s):
				return { spend: s.length, broke: false };
			case OptSpace(s):
				// In flat measurement, OptSpace contributes its length —
				// flat layout always flushes the lead's optional trailing
				// space (the suppression only happens at render time on
				// break-mode `Line`).
				return { spend: s.length, broke: false };
			case OptSpaceSkipAfterHardline:
				// In flat measurement, treat as a single-byte space —
				// the runtime drop only fires when `lastEmit==Hardline`,
				// which by definition cannot happen inside a `fitsFlat`
				// probe (the probe walks pure flat shape).
				return { spend: 1, broke: false };
			case Line(flat):
				// A hard line (flat starts with "\n") forces the
				// measurement to refuse flatten regardless of remaining
				// budget — short hardline-bearing content (a switch
				// with one case body) would otherwise pass the budget
				// check by length alone and the parent Group would
				// commit to MFlat, causing the renderer to emit
				// hardlines without any indent. ω-break-group.
				if (D.isHardline(flat)) return { spend: 0, broke: true };
				return { spend: flat.length, broke: false };
			case OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline:
				// All three opt-hardline variants are hardlines by intent
				// and can never flatten. Mirror the `Line('\n')`
				// budget=-1 path: any enclosing Group containing
				// one must commit to MBreak.
				return { spend: 0, broke: true };
			case Nest(n, inner):
				local.push(new Frame(f.indent + n, MFlat, inner));
				return { spend: 0, broke: false };
			case Concat(items):
				var j: Int = items.length;
				while (--j >= 0) local.push(new Frame(f.indent, MFlat, items[j]));
				return { spend: 0, broke: false };
			case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _):
				// Flat measurement of Fill: items joined by sep flat.
				// `tailReserve` is a render-time per-item-fit knob, NOT
				// a flat-width adjustment — irrelevant when the enclosing
				// Group asks "does the whole Fill fit on one line".
				// FillWithRestProbe shares semantic at static measurement —
				// rest-probe is a render-time decision, identical to plain
				// Fill in `fitsFlat`.
				var k: Int = items.length;
				while (k > 0) {
					k--;
					local.push(new Frame(f.indent, MFlat, items[k]));
					if (k > 0) local.push(new Frame(f.indent, MFlat, sep));
				}
				return { spend: 0, broke: false };
			case Group(inner), GroupWithRestProbe(inner), IfBreak(_, inner), IfWidthExceeds(_, _, inner), IfFirstLineExceeds(_, _, inner),
				IfLineExceeds(_, _, inner), IfResidualLineExceeds(_, _, inner), IfFullLineExceeds(_, _, inner),
				IfNaturalFirstLineExceeds(_, _, inner), IfNaturalFirstLineExceedsWithRest(_, _, inner),
				IfNaturalFirstLineFitsOpenDelim(_, _, inner), IfArrowContinuationFits(_, _, _, _, inner),
				IfArrowContinuationFitsWithRest(_, _, _, _, inner), IfIndentWidthExceeds(_, _, _, inner),
				IfGluedFirstLineExceeds(_, _, _, inner), IfTrailingCommentOverflows(_, _, _, _, inner), Flatten(inner), WrapBoundary(inner),
				LeadingBreak(_, inner), BreakCommit(_, inner), HardFlatten(inner), CollapseProbe(inner), CollapseAddProbe(inner),
				CollapseBoolProbe(inner), CollapseChainProbe(inner), ConditionalMarkerZero(inner), ConditionalMarkerDecrease(inner),
				BreakMark(inner, _):
				// Single-child transparent descend at the same indent in MFlat.
				// A `Group`'s nested flat content; the flat side of every
				// render-time `If*` probe (the column/first-line/rest-of-stack/
				// natural-first-line decisions are all render-time, transparent
				// to an enclosing Group's static flat-width measurement); the
				// ω-force-flat-engine markers (render-time state, slice B's
				// dispatch lives in `render`, not here); and the cond-indent
				// markers (col-0 / -1 re-indent is render-only and never
				// narrows the fit budget) — all contribute their inner doc flat.
				local.push(new Frame(f.indent, MFlat, inner));
				return { spend: 0, broke: false };
		}
	}

	/**
	 * One step of the rest-of-stack flat-width walk shared by
	 * `flatTokenWidthOfRestStack` (`bgDescend == false`) and
	 * `naturalRestStackWidth` (`bgDescend == true`). Pushes structural
	 * children onto `inner`. Returns the flat width contributed by `node.doc`
	 * and whether a hardline / broken `Line` boundary terminates the walk.
	 *
	 * `bgDescend` picks the `BodyGroup` arm: descend inline body content, or
	 * defer it (BG decides its own layout, Departure 2). Every RENDER probe
	 * defers — a trailing BG is a movable fitLine body and must not decide the
	 * header line's layout (ω-header-wrap-ladder).
	 */
	private static function restNodeWidth(
		node: { doc: Doc, mode: Mode }, inner: Array<{ doc: Doc, mode: Mode }>, bgDescend: Bool
	): { add: Int, aborted: Bool } {
		switch node.doc {
			case Empty:
				return { add: 0, aborted: false };
			case Text(s):
				return { add: s.length, aborted: false };
			case OptSpace(s):
				return { add: s.length, aborted: false };
			case OptSpaceSkipAfterHardline:
				return { add: 1, aborted: false };
			case Line(flat):
				if (node.mode == MBreak) return { add: 0, aborted: true };
				if (D.isHardline(flat)) return { add: 0, aborted: true };
				return { add: flat.length, aborted: false };
			case OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline:
				return { add: 0, aborted: true };
			case BodyGroup(innerDoc):
				// The sister-walker differentiator: Full descends inline body
				// content; plain defers (BG decides own layout, Departure 2) —
				// EXCEPT a cuddled block body whose ` {` head rides the current
				// rendered line before the body's own hardline. Count that leading
				// prefix (the `{`) and terminate the trailing scan so the
				// functionSignature rest-probe sees the true line width: a
				// 141-column `):Ret {` signature must wrap, not hug at the 140
				// limit (its `{` was the missing column). A fully inline body
				// (no hardline on its first line) stays deferred, so the cond-wrap
				// rest-probe never pulls an inline for/while body onto the header.
				//
				// That EXCEPT is not a special case, it is the CURRENT-LINE
				// question answered correctly, and `flatFirstLineStep` answers it
				// the same way under `bgPrefix == true`. The call BELOW
				// deliberately passes `false` and keeps the LESS accurate answer:
				// it is this arm's own committed-vs-movable classifier, and a
				// nested body that is itself COMMITTED would otherwise make every
				// `for (…) if (…) { … }` read as committed here. That reading is
				// what render does; the REST-STACK consumers downstream — this arm
				// is reached only through `flatTokenWidthOfRestStack` — are simply
				// calibrated against the deferring one, so charging here wraps
				// headers that fit. `flatTokenWidthFirstLine`'s doc says why this
				// is calibration debt rather than a second question. Flipping this
				// `false` to `true` leaves the suite green and the corpus
				// byte-identical, and drifts only the very `for (…) if (…) { … }`
				// shape named above, to a worse one: the inner call's argument list
				// breaks instead of the condition. A whole-tree byte oracle was all
				// that guarded the literal before — it names no mechanism and goes
				// quiet the moment the tree is reformatted.
				// `BodyGroupPrefixChargeConsumerTest`
				// `.testRestStackDefersACommittedNestedBody` now asks this arm its
				// own question, and is the ONE test the flip flips.
				if (bgDescend) {
					inner.push({ doc: innerDoc, mode: MFlat });
					return { add: 0, aborted: false };
				}
				final prefix: { width: Int, broke: Bool } = flatTokenWidthFirstLineWithBreak(innerDoc, false);
				return prefix.broke ? { add: prefix.width, aborted: true } : { add: 0, aborted: false };
			case Concat(items):
				var k: Int = items.length;
				while (--k >= 0) inner.push({ doc: items[k], mode: node.mode });
				return { add: 0, aborted: false };
			case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _):
				var k: Int = items.length;
				while (k > 0) {
					k--;
					inner.push({ doc: items[k], mode: MFlat });
					if (k > 0) inner.push({ doc: sep, mode: MFlat });
				}
				return { add: 0, aborted: false };
			case IfNaturalFirstLineExceeds(_, _, innerDoc), IfNaturalFirstLineExceedsWithRest(_, _, innerDoc):
				// An `IfNaturalFirstLineExceeds` relocates its content to its own
				// line when that content's natural first line overflows `lineWidth`
				// (the typed var-init `=`-break emitted by
				// `breakAfterLeadOnOverflowWrap`). A trailing-width lookahead
				// must treat it as a break boundary: abort here instead of
				// descending its flat branch, so the rest-probe stops at the `=`
				// (matching fork's post-`=`-break `lengthAfter`) rather than
				// counting a RHS that will actually break onto the next line, which
				// would over-wrap the LHS type-param list. The BG-descending walk
				// (`bgDescend == true`: the chain `IfFullLineExceeds` inline-body probe)
				// instead descends the flat branch -- the chain-wrap decision assumes a
				// flat body sharing the line, so it must measure the full trailing width
				// (same category as the `BodyGroup` Departure-2 split).
				if (bgDescend) {
					inner.push({ doc: innerDoc, mode: MFlat });
					return { add: 0, aborted: false };
				}
				return { add: 0, aborted: true };
			case IfBreak(brDoc, flDoc):
				// ω-fitline-body-glue: `IfBreak` is the ONE conditional this walk can
				// resolve — its selector IS the enclosing group's mode, which the
				// frame already carries. Descending the FLAT side inside a BROKEN
				// frame measures content the renderer will not put on this line: the
				// FitLine body-placement `IfBreak` (`buildBodyFitExpr`) hides a glue
				// probe on its break side, and a flat descend counted the body's
				// whole flat width as trailing width for the condition's own wrap
				// probe — which then wrapped a condition that fits.
				inner.push({ doc: node.mode == MBreak ? brDoc : flDoc, mode: node.mode });
				return { add: 0, aborted: false };
			case Group(innerDoc), GroupWithRestProbe(innerDoc), IfWidthExceeds(_, _, innerDoc), IfFirstLineExceeds(_, _, innerDoc),
				IfLineExceeds(_, _, innerDoc), IfResidualLineExceeds(_, _, innerDoc), IfFullLineExceeds(_, _, innerDoc),
				IfNaturalFirstLineFitsOpenDelim(_, _, innerDoc), IfArrowContinuationFits(_, _, _, _, innerDoc),
				IfArrowContinuationFitsWithRest(_, _, _, _, innerDoc), IfIndentWidthExceeds(_, _, _, innerDoc),
				IfGluedFirstLineExceeds(_, _, _, innerDoc), IfTrailingCommentOverflows(_, _, _, _, innerDoc):
				// Static walk: descend in MFlat. Runtime Group decision is
				// unknowable here; flat-side measurement matches the cascade
				// rule semantic. The natural-first-line / rest-of-stack probes
				// are render-time decisions — this static walk sees only the
				// flat shape. GroupWithRestProbe shares semantic at static walk.
				inner.push({ doc: innerDoc, mode: MFlat });
				return { add: 0, aborted: false };
			case Nest(_, innerDoc), BreakCommit(_, innerDoc), LeadingBreak(_, innerDoc), Flatten(innerDoc), WrapBoundary(innerDoc),
				HardFlatten(innerDoc), CollapseProbe(innerDoc), CollapseAddProbe(innerDoc), CollapseBoolProbe(innerDoc),
				CollapseChainProbe(innerDoc), ConditionalMarkerZero(innerDoc), ConditionalMarkerDecrease(innerDoc), BreakMark(innerDoc, _):
				// Mode-preserving transparent descend: Nest, the ω-force-flat-
				// engine markers (rest-of-stack probe measures structural
				// width — force-flat markers add none), and the cond-indent
				// markers all descend `inner` keeping the frame's mode.
				inner.push({ doc: innerDoc, mode: node.mode });
				return { add: 0, aborted: false };
		}
	}

	/**
	 * One step of `naturalFirstLineGluable`'s walk. Pushes next natural frames
	 * onto `stack`. Returns the column width contributed by `node.doc`, whether
	 * the first line is terminated, and — when a text run was emitted — the
	 * "ends at an open delimiter" verdict (`delim`, `null` when no text emitted
	 * this step) that drives the leading-break glue decision.
	 */
	private static function naturalGluableStep(
		node: {
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		},
		stack: Array<{
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		}>,
		width: Int, col: Int
	): { add: Int, aborted: Bool, delim: Null<Bool> } {
		switch node.doc {
			case Empty:
				return { add: 0, aborted: false, delim: null };
			case Text(s, _, tag):
				// A line comment trailing an open delimiter (`{ // note`) leaves the line ending at that delimiter.
				if (s.length > 0)
					return { add: s.length, aborted: false, delim: tag == LeafTag.LineComment ? null : DocMeasure.leafLeavesOpen(s, tag) };
				return { add: 0, aborted: false, delim: null };
			case Line(flat):
				if (D.isHardline(flat)) return { add: 0, aborted: true, delim: null };
				if (node.mode == MBreak) return { add: 0, aborted: true, delim: null };
				if (flat.length > 0) return { add: flat.length, aborted: false, delim: DocMeasure.leafLeavesOpen(flat, null) };
				return { add: 0, aborted: false, delim: null };
			case OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline:
				return { add: 0, aborted: true, delim: null };
			case OptSpace(s):
				return { add: s.length, aborted: false, delim: DocMeasure.leafLeavesOpen(s, null) };
			case OptSpaceSkipAfterHardline:
				return { add: 1, aborted: false, delim: null };
			case _:
				// Structural / descend arms contribute no width or delim of
				// their own — they only push the next natural frame(s).
				naturalGluableStructural(node, stack, width, col);
				return { add: 0, aborted: false, delim: null };
		}
	}

	/**
	 * Push the resolved frame for an `If*Exceeds` probe onto a natural-frame
	 * `stack`. Mirrors render's `If*Exceeds` arm: in a force-flat region the
	 * flat side is kept (MFlat); otherwise `crosses` picks the break or flat
	 * side, and a crossing commits the pushed frame to MBreak. Shared by
	 * `naturalGluableStep` and `naturalWidthStep`.
	 */
	private static function pushNaturalExceeds(
		stack: Array<{
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		}>,
		node: {
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		},
		breakDoc: Doc, flatDoc: Doc, crosses: Bool
	): Void {
		stack.push(
			if (node.forceFlat)
				{
					doc: flatDoc,
					indent: node.indent,
					mode: MFlat,
					forceFlat: true
				}
			else
				{
					doc: crosses ? breakDoc : flatDoc,
					indent: node.indent,
					mode: crosses ? MBreak : node.mode,
					forceFlat: false
				}
		);
	}

	/**
	 * Push a `Group` / `BodyGroup`'s inner onto a natural-frame `stack`,
	 * resolving its mode by its own fit at the running column — a faithful
	 * mirror of render's `Group`/`BodyGroup` arm (`forceFlat` short-circuits
	 * to flat, else `fitsFlat(width - col, ...)` decides). Shared by
	 * `naturalGluableStep` and `naturalWidthStep`. NOTE: BodyGroup is handled
	 * HERE (same as render), NOT deferred — deferring would under-measure a
	 * RHS whose own body breaks.
	 */
	private static function pushNaturalGroup(
		stack: Array<{
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		}>,
		node: {
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		},
		inner: Doc, width: Int, col: Int, restWidth: Int
	): Void {
		if (node.forceFlat)
			stack.push({
				doc: inner,
				indent: node.indent,
				mode: MFlat,
				forceFlat: true
			});
		else if (fitsFlat(width - col - restWidth, node.indent, inner))
			stack.push({
				doc: inner,
				indent: node.indent,
				mode: MFlat,
				forceFlat: false
			});
		else
			stack.push({
				doc: inner,
				indent: node.indent,
				mode: MBreak,
				forceFlat: false
			});
	}

	/**
	 * The structural / descend arms of `naturalGluableStep` — every `node.doc`
	 * that contributes no width or open-delim verdict of its own, only pushing
	 * the next natural frame(s) onto `stack`. Split out of the step so both it
	 * and the leaf-content half stay below the complexity bound.
	 */
	private static function naturalGluableStructural(
		node: {
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		},
		stack: Array<{
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		}>,
		width: Int, col: Int
	): Void {
		switch node.doc {
			case Nest(n, inner):
				final nextIndent: Int = node.mode == MBreak ? node.indent + n : node.indent;
				stack.push({
					doc: inner,
					indent: nextIndent,
					mode: node.mode,
					forceFlat: node.forceFlat
				});
			case Concat(items):
				var i: Int = items.length;
				while (--i >= 0) stack.push({
					doc: items[i],
					indent: node.indent,
					mode: node.mode,
					forceFlat: node.forceFlat
				});
			case Group(inner), GroupWithRestProbe(inner), BodyGroup(inner):
				pushNaturalGroup(stack, node, inner, width, col, 0);
			case IfBreak(breakDoc, flatDoc):
				final picked: Doc = node.forceFlat || node.mode == MFlat ? flatDoc : breakDoc;
				stack.push({
					doc: picked,
					indent: node.indent,
					mode: node.mode,
					forceFlat: node.forceFlat
				});
			case IfWidthExceeds(nn, breakDoc, flatDoc), IfLineExceeds(nn, breakDoc, flatDoc), IfResidualLineExceeds(nn, breakDoc, flatDoc),
				IfFullLineExceeds(nn, breakDoc, flatDoc):
				// No rest-stack lookahead is needed here: the cond's own
				// first line determines glue-vs-open; the trailing ` {`
				// lookahead is already covered by the width arm of the
				// sibling `naturalFirstLineWidth` probe in the render
				// decision. Resolve flat unless forced — these probes never
				// sit at the head of a cond's flatShape spine.
				pushNaturalExceeds(stack, node, breakDoc, flatDoc, col + DocMeasure.flatTokenWidth(flatDoc) >= nn);
			case IfNaturalFirstLineExceeds(nn, breakDoc, flatDoc), IfNaturalFirstLineExceedsWithRest(nn, breakDoc, flatDoc):
				// Self-class sibling: resolve recursively at the running col
				// over a strictly smaller subtree (mirror the width probe's
				// own arm; bounded by the finite tree).
				pushNaturalExceeds(stack, node, breakDoc, flatDoc, naturalFirstLineWidth(flatDoc, col, node.indent, width) >= nn);
			case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _):
				// Flat interleave tagged with node.mode (so a broken sep's
				// Line terminates the first line). Mirror `naturalFirstLine
				// Width`'s Fill arm; the canonical consumer does not place a
				// bare Fill as the probed flatDoc head.
				var k: Int = items.length;
				while (k > 0) {
					k--;
					stack.push({
						doc: items[k],
						indent: node.indent,
						mode: node.mode,
						forceFlat: node.forceFlat
					});
					if (k > 0) stack.push({
						doc: sep,
						indent: node.indent,
						mode: node.mode,
						forceFlat: node.forceFlat
					});
				}
			case Flatten(inner), HardFlatten(inner):
				// Enter force-flat region (mirror render's Flatten arm):
				// push inner MFlat + forceFlat=true so every nested Group
				// stays flat until a WrapBoundary resets the flag.
				stack.push({
					doc: inner,
					indent: node.indent,
					mode: MFlat,
					forceFlat: true
				});
			case WrapBoundary(inner):
				// Reset force-flat (mirror render's WrapBoundary arm): mode
				// preserved, forceFlat=false so a nested wrap-cascade's
				// Groups re-evaluate their own fit and may break.
				stack.push({
					doc: inner,
					indent: node.indent,
					mode: node.mode,
					forceFlat: false
				});
			case IfFirstLineExceeds(_, _, inner), IfNaturalFirstLineFitsOpenDelim(_, _, inner), IfArrowContinuationFits(_, _, _, _, inner),
				IfArrowContinuationFitsWithRest(_, _, _, _, inner), IfIndentWidthExceeds(_, _, _, inner),
				IfGluedFirstLineExceeds(_, _, _, inner), IfTrailingCommentOverflows(_, _, _, _, inner), CollapseProbe(inner),
				CollapseAddProbe(inner), CollapseBoolProbe(inner), CollapseChainProbe(inner), ConditionalMarkerZero(inner),
				ConditionalMarkerDecrease(inner), BreakMark(inner, _), LeadingBreak(_, inner), BreakCommit(_, inner):
				// Preserve-mode transparent descend to the flat / inner doc:
				// the callarg under-wrap probe (`IfFirstLineExceeds`), the
				// nested cond-paren-glue probes (render-time, seen flat here),
				// the collapse probes, and the cond-indent markers all forward
				// their inner doc keeping the frame's mode + forceFlat.
				stack.push({
					doc: inner,
					indent: node.indent,
					mode: node.mode,
					forceFlat: node.forceFlat
				});
			case Empty, Text(_), Line(_), OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline, OptSpace(_),
				OptSpaceSkipAfterHardline:
				// Leaf-content arms — handled by `naturalGluableStep`; never
				// reached here (this helper is its `case _` delegate).
				throw 'unreachable leaf in naturalGluableStructural';
		}
	}

	/**
	 * Rest-of-stack flat width over a `naturalFirstLineWidth` natural-frame
	 * `stack`: the same-line content the pending work-stack will still emit
	 * AFTER the current `If*Exceeds` node, up to the first hardline — our
	 * pending stack IS that lookahead. A chain's `IfFullLineExceeds` must see
	 * the trailing close-delims (`))`, `;`) that ride the same line, or it
	 * under-fires and the chain stays flat when render would break it. Walks
	 * with `bgDescend == true`, unlike render's own rest walk; the difference
	 * is inert for this walker's consumers (see the `IfLineExceeds` arm).
	 */
	private static function naturalRestStackWidth(stack: Array<{
		doc: Doc,
		indent: Int,
		mode: Mode,
		forceFlat: Bool
	}>): Int {
		var total: Int = 0;
		var i: Int = stack.length - 1;
		var aborted: Bool = false;
		while (i >= 0 && !aborted) {
			final f: {
				doc: Doc,
				indent: Int,
				mode: Mode,
				forceFlat: Bool
			} = stack[i];
			i--;
			final inner: Array<{ doc: Doc, mode: Mode }> = [{ doc: f.doc, mode: f.mode }];
			while (inner.length > 0 && !aborted) {
				final nd: Null<{ doc: Doc, mode: Mode }> = inner.pop();
				if (nd == null) break;
				final step: { add: Int, aborted: Bool } = restNodeWidth(nd, inner, true);
				total += step.add;
				aborted = step.aborted;
			}
		}
		return total;
	}

	/**
	 * One step of `naturalFirstLineWidth`'s walk. Pushes next natural frames
	 * onto `stack`. Returns the column width contributed by `node.doc` and
	 * whether the first line is terminated. Leaf-content arms are handled here;
	 * structural / descend arms forward to `naturalWidthStructural`.
	 */
	private static function naturalWidthStep(
		node: {
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		},
		stack: Array<{
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		}>,
		width: Int, col: Int, resolveOpenDelim: Bool = false, trailWidth: Int = 0
	): { add: Int, aborted: Bool } {
		switch node.doc {
			case Empty:
				return { add: 0, aborted: false };
			case Text(s):
				// omega-verbatim-firstline (decl-init sibling): a VERBATIM
				// multi-line token -- a raw multi-line string literal, a
				// `#if ... #end` token-splice raw -- emits its own newlines
				// through ONE `Text`, so the first physical line ends at the
				// first of them and this walk stops there exactly as it does
				// on a hardline. Summing the whole token instead reports a
				// width no line ever reaches, and the lead-break the probe
				// then fires shortens nothing: every line after the first is
				// emitted byte for byte whatever the enclosing layout decides.
				// Flat-projection sibling of the same rule:
				// `embeddedLineWidths`, whose doc-comment carries why this arm
				// cannot delegate to it and why it needs no LAST-line half.
				final nl: Int = s.indexOf('\n');
				if (nl >= 0) return { add: nl, aborted: true };
				return { add: s.length, aborted: false };
			case Line(flat):
				if (D.isHardline(flat))
					// Forced hardline always terminates the first line.
					return { add: 0, aborted: true };
				if (node.mode == MBreak)
					// Soft line inside a BROKEN Group renders as a newline.
					return { add: 0, aborted: true };
				// Soft line inside a FLAT Group renders as its flat string.
				return { add: flat.length, aborted: false };
			case OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline:
				// All three are hardlines by intent (mirror
				// `flatTokenWidthFirstLine`); treat as a first-line
				// terminator (their render-time drops can't be predicted).
				return { add: 0, aborted: true };
			case OptSpace(s):
				return { add: s.length, aborted: false };
			case OptSpaceSkipAfterHardline:
				return { add: 1, aborted: false };
			case _:
				// Structural / descend arms contribute no width of their own —
				// they only push the next natural frame(s).
				naturalWidthStructural(node, stack, width, col, resolveOpenDelim, trailWidth);
				return { add: 0, aborted: false };
		}
	}

	/**
	 * The structural / descend arms of `naturalWidthStep` — every `node.doc`
	 * that contributes no width of its own, only pushing the next natural
	 * frame(s) onto `stack`. Split out of the step so both halves stay below
	 * the complexity bound. Differs from `naturalGluableStructural` only in the
	 * rest-of-stack lookahead the `IfLineExceeds` / `IfFullLineExceeds` arms add
	 * to their crossing test.
	 */
	private static function naturalWidthStructural(
		node: {
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		},
		stack: Array<{
			doc: Doc,
			indent: Int,
			mode: Mode,
			forceFlat: Bool
		}>,
		width: Int, col: Int, resolveOpenDelim: Bool = false, trailWidth: Int = 0
	): Void {
		switch node.doc {
			case Nest(n, inner):
				// Indent bump observed only on a hardline in MBreak
				// (mirrors render loop Nest arm). Propagate mode + forceFlat.
				final nextIndent: Int = node.mode == MBreak ? node.indent + n : node.indent;
				stack.push({
					doc: inner,
					indent: nextIndent,
					mode: node.mode,
					forceFlat: node.forceFlat
				});
			case Concat(items):
				var i: Int = items.length;
				while (--i >= 0) stack.push({
					doc: items[i],
					indent: node.indent,
					mode: node.mode,
					forceFlat: node.forceFlat
				});
			case Group(inner), BodyGroup(inner):
				// THE natural decision: resolve THIS Group by its own fit at the
				// running column (`pushNaturalGroup`). BodyGroup is handled HERE
				// (same as render), NOT deferred — deferring it would under-
				// measure a RHS whose own body breaks, hiding the overflow from
				// the parent =-probe.
				pushNaturalGroup(stack, node, inner, width, col, 0);
			case GroupWithRestProbe(inner):
				// ω-natural-trailwidth: the rest-aware Group keeps its bias inside
				// the probe. Two sources feed it: `naturalRestStackWidth` for the
				// pending items of THIS walk, and `trailWidth` for what rides the
				// same rendered line AFTER the whole probed doc — content the walk
				// cannot see because it lives in the ENCLOSING render stack.
				//
				// The statement terminator is exactly that. `return [ … ];` puts
				// the `;` outside the probed value (`@:trailOpt(';')` on the ctor),
				// so a collection whose flat width equals the remaining budget
				// EXACTLY resolves flat here, the natural first line comes out as
				// the whole value, and the enclosing probe breaks after the keyword
				// — stranding a bare `return` while the value then fits the
				// continuation. Counting the terminator makes the collection break
				// instead: the natural first line is `return [`, the keyword stays
				// glued, and the value wraps inside its own brackets.
				// The whole mechanism is opt-in per probe: `trailWidth == 0` means
				// the caller did not ask for it, and the arm then measures exactly
				// as the plain `Group` one does — byte-parity for every consumer
				// that stayed on the legacy measure.
				pushNaturalGroup(stack, node, inner, width, col, trailWidth == 0 ? 0 : naturalRestStackWidth(stack) + trailWidth);
			case IfBreak(breakDoc, flatDoc):
				// Pick by mode (mirrors render IfBreak): forceFlat or MFlat
				// -> flat side; MBreak -> break side. Propagate forceFlat.
				final picked: Doc = node.forceFlat || node.mode == MFlat ? flatDoc : breakDoc;
				stack.push({
					doc: picked,
					indent: node.indent,
					mode: node.mode,
					forceFlat: node.forceFlat
				});
			case IfWidthExceeds(nn, breakDoc, flatDoc):
				pushNaturalExceeds(stack, node, breakDoc, flatDoc, col + DocMeasure.flatTokenWidth(flatDoc) >= nn);
			case IfLineExceeds(nn, breakDoc, flatDoc), IfFullLineExceeds(nn, breakDoc, flatDoc):
				// Own flat width PLUS the rest-of-stack lookahead (the same-line
				// content the pending work-stack will still emit). The lookahead
				// lets a chain probe see trailing close-delims that ride the same
				// line and break. APPROXIMATION: naturalRestStackWidth BG-DESCENDS
				// whereas render's rest walk defers. The canonical assignment-RHS
				// consumer never sits an IfLineExceeds head with a trailing
				// same-line body BodyGroup, so descend-vs-defer is inert here —
				// one rest walker suffices (YAGNI).
				pushNaturalExceeds(
					stack, node, breakDoc, flatDoc, col + DocMeasure.flatTokenWidth(flatDoc) + naturalRestStackWidth(stack) >= nn
				);
			case IfResidualLineExceeds(nn, breakDoc, flatDoc):
				// ω-arrow-residual-linewrap: the arrow-body wrap marker's natural
				// resolution DEFERS the rest-of-line to this enclosing measurer —
				// NO `naturalRestStackWidth` term (unlike the `IfLineExceeds` arm
				// above). The arrow contributes only its own flat body width, so an
				// enclosing `IfNaturalFirstLineFitsOpenDelim` (`&&`/`||` condition
				// chain) / `IfNaturalFirstLineExceeds` (assignment) sees the arrow's
				// FULL flat contribution and its own first-line overflow, and breaks
				// FIRST instead of the arrow's break-point pre-empting it (fork's
				// LATE-pass `applyArrowWrapping` — the arrow is last-resort).
				pushNaturalExceeds(stack, node, breakDoc, flatDoc, col + DocMeasure.flatTokenWidth(flatDoc) >= nn);
			case IfNaturalFirstLineExceeds(nn, breakDoc, flatDoc), IfNaturalFirstLineExceedsWithRest(nn, breakDoc, flatDoc):
				// Self-reference: resolve recursively at the running col
				// over a strictly smaller subtree (bounded by finite tree).
				pushNaturalExceeds(
					stack, node, breakDoc, flatDoc,
					naturalFirstLineWidth(flatDoc, col, node.indent, width, resolveOpenDelim, trailWidth) >= nn
				);
			case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _):
				// Flat interleave tagged with node.mode (so a broken sep's
				// Line terminates the first line). Slight over-measure when
				// items pack onto multiple lines; the canonical consumer
				// (assignment RHS) does not place a bare Fill as the probed
				// flatDoc head. See Doc stanza.
				var k: Int = items.length;
				while (k > 0) {
					k--;
					stack.push({
						doc: items[k],
						indent: node.indent,
						mode: node.mode,
						forceFlat: node.forceFlat
					});
					if (k > 0) stack.push({
						doc: sep,
						indent: node.indent,
						mode: node.mode,
						forceFlat: node.forceFlat
					});
				}
			case Flatten(inner), HardFlatten(inner):
				// Enter force-flat region (mirror render's Flatten arm):
				// push inner MFlat + forceFlat=true so every nested Group
				// stays flat until a WrapBoundary resets the flag.
				// `HardFlatten` is treated as `Flatten` here (documented
				// increment-2 approximation: this measurer tracks a single
				// `forceFlat` bool, not the WrapBoundary-surviving `hardFlat`
				// state; inert for the `IfNaturalFirstLineExceeds` consumer
				// whose flatDoc never contains HardFlatten).
				stack.push({
					doc: inner,
					indent: node.indent,
					mode: MFlat,
					forceFlat: true
				});
			case WrapBoundary(inner):
				// Reset force-flat (mirror render's WrapBoundary arm): mode
				// preserved, forceFlat=false so a nested wrap-cascade's
				// Groups re-evaluate their own fit and may break.
				stack.push({
					doc: inner,
					indent: node.indent,
					mode: node.mode,
					forceFlat: false
				});
			case IfNaturalFirstLineFitsOpenDelim(nn, breakDoc, flatDoc) if (resolveOpenDelim):
				// ω-rhs-call-open: for a `return`/`=` RHS natural-first-line probe
				// (`resolveOpenDelim`), resolve this open-delim decision the way
				// render's own `IfNaturalFirstLineFitsOpenDelim` arm does — glue vs
				// OPEN at the running column — instead of descending the GLUED
				// `flatDoc` unconditionally. When the probe OPENS the delimiter
				// (not gluable), the natural first line must cap at that open delim
				// (the `breakDoc`'s leading `Line` terminates it), matching what
				// render emits — so the enclosing `IfNaturalFirstLineExceeds` keeps
				// the `return`/`=` glued and opens the call paren (fork parity)
				// rather than mis-measuring the value's full flat width and breaking
				// the operator. The `fitsD` sub-measure stays legacy (no resolve),
				// mirroring render's own glue probe. OUTSIDE a RHS probe
				// (`resolveOpenDelim == false`, e.g. a nested open-delim inside a
				// sibling expr-paren-open decision) the arm below keeps the flat
				// descend — byte-inert.
				final fitsD: Bool = naturalFirstLineWidth(flatDoc, col, node.indent, width) < nn;
				final gluableD: Bool = naturalFirstLineGluable(flatDoc, col, node.indent, width);
				final glueD: Bool = fitsD && gluableD;
				stack.push({
					doc: glueD ? flatDoc : breakDoc,
					indent: node.indent,
					mode: glueD ? node.mode : MBreak,
					forceFlat: node.forceFlat
				});
			case IfFirstLineExceeds(_, _, inner), IfNaturalFirstLineFitsOpenDelim(_, _, inner), IfArrowContinuationFits(_, _, _, _, inner),
				IfArrowContinuationFitsWithRest(_, _, _, _, inner), IfIndentWidthExceeds(_, _, _, inner),
				IfGluedFirstLineExceeds(_, _, _, inner), IfTrailingCommentOverflows(_, _, _, _, inner), CollapseProbe(inner),
				CollapseAddProbe(inner), CollapseBoolProbe(inner), CollapseChainProbe(inner), ConditionalMarkerZero(inner),
				ConditionalMarkerDecrease(inner), BreakMark(inner, _), LeadingBreak(_, inner), BreakCommit(_, inner):
				// Preserve-mode transparent descend to the flat / inner doc:
				// the callarg under-wrap probe (`IfFirstLineExceeds` — the
				// NoWrap-pinned call paren is measured kept-flat for the parent
				// =-break decision), the nested cond-paren-glue probes (render-
				// time, seen flat here), the collapse probes, and the cond-
				// indent markers all forward their inner doc keeping the frame's
				// mode + forceFlat. A genuinely WRAPPABLE sub-bracket inside the
				// IfFirstLineExceeds flatDoc still breaks via the Group arm
				// (forceFlat reset behind a WrapBoundary).
				stack.push({
					doc: inner,
					indent: node.indent,
					mode: node.mode,
					forceFlat: node.forceFlat
				});
			case Empty, Text(_), Line(_), OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline, OptSpace(_),
				OptSpaceSkipAfterHardline:
				// Leaf-content arms — handled by `naturalWidthStep`; never
				// reached here (this helper is its `case _` delegate).
				throw 'unreachable leaf in naturalWidthStructural';
		}
	}

	/**
	 * Resolve and push the chosen branch of an `If*Exceeds` family node onto
	 * the render `stack`. Pure: reads `col`/`width`/`f`, pushes onto the
	 * passed `stack` (and records measure-only decisions into `decisions`),
	 * mutates no scalar layout accumulator. Extracted verbatim from
	 * `render`'s dispatch switch — see each arm comment for the per-ctor
	 * semantic.
	 */
	private static function pushExceedsBranch(
		f: Frame, stack: Array<Frame>, col: Int, pendingSpace: Int, width: Int,
		decisions: Null<Array<{ node: Doc, crosses: Bool, ?indent: Int }>>
	): Void {
		switch (f.doc) {
			case IfBreak(_, _), IfWidthExceeds(_, _, _), IfFirstLineExceeds(_, _, _), IfLineExceeds(_, _, _), IfResidualLineExceeds(_, _, _):
				// Flat-width family — flat-token measurer feeds a `crosses`
				// test, no measure-only capture. Delegated to the static
				// `pushFlatWidthBranch`.
				pushFlatWidthBranch(f, stack, col, pendingSpace, width);
			case IfFullLineExceeds(n, breakDoc, flatDoc):
				// Sibling of `IfLineExceeds`. Both the primitive's own
				// subtree (`flatTokenWidth`) and the rest-of-stack
				// lookahead (`restWidth` below) DEFER `BodyGroup`, so
				// neither a lambda body BG inside one of `flatDoc`'s
				// segments nor a movable fitLine body that follows on
				// the same source line inflates the probe. Slice
				// ω-iffulllineexceeds-primitive introduced the
				// primitive with a calibration-gated rest walk;
				// ω-header-wrap-ladder removed the gate — counting the
				// body broke a chain whose own header line fitted.
				//
				// Mode propagation matches `IfLineExceeds`: brk-side
				// forces `MBreak` (slice ω-iflineexceeds-brk-mode
				// sister-arm sweep); flat-side preserves `f.mode`.
				// Kept inline (NOT in a push-family helper) because it
				// alone reads/writes the measure-only `decisions` side list.
				if (f.forceFlat) {
					stack.push(new Frame(f.indent, f.mode, flatDoc, true, f.hardFlat));
					// Measure-only capture: inside a force-flat region the
					// flat branch is always taken (record `false` = no open).
					decisions?.push({ node: f.doc, crosses: false });
				} else {
					// `pendingSpace` restores an un-flushed OptSpace preceding this
					// paren (`x = (chain) / 2` — the ` ` after `=` is pending, not
					// yet in `col`, but it lands on the flat line before the open
					// delim). Without it a paren-open probe under-counts the
					// physical line by one and a `(chain) OP y;` at exactly
					// maxLineLength + 1 stays glued (fork opens it).
					//
					// GATED on `n > width`: only the strict-`>` paren-open probes
					// (`expressionParenHardFlatten`, emitted at `lineWidth + 1`)
					// want it. Other IfFullLineExceeds consumers — e.g. a rest-aware
					// method-chain break emitted at `lineWidth` (n == width) — are
					// calibrated to the un-flushed column and would over-fire (wrap
					// a chain that fits) if the pending space were added.
					final effPending: Int = n > width ? pendingSpace : 0;
					// ω-header-wrap-ladder: EVERY `IfFullLineExceeds` consumer defers
					// a trailing `BodyGroup`. A BG after the probe is a MOVABLE
					// fitLine body (`case P if (c): BODY`, `for (cond) BODY`) that
					// drops to its own line whenever the shared line overflows, so
					// counting it decides the header's layout by the body's width:
					// it opens a paren whose own line fits (the case-guard label
					// tear) and — the reason this stopped being calibration-gated —
					// it breaks a FITTING method chain over its links, after which
					// the now-short last link happily re-glues the body onto its
					// `))`. Measuring the header ALONE is what makes the ladder's
					// step 2 (flat header, body on the next line) reachable.
					final fireAt: Int = fireAtFor(n, width, flatDoc);
					// The rest is measured up to where a later construct on this line
					// will break by itself (`siblingRestStep`), not as flat content: of
					// two parens only the one whose span crosses opens, and a paren that
					// fits stays glued when the line fits up to the next paren's, or a
					// crossing argument list's, open delimiter.
					final flatWidth: Int = DocMeasure.flatTokenWidth(flatDoc);
					final lineAsker: Bool = breaksLineAlone(breakDoc);
					final restWidth: Int = flatTokenWidthOfRestStack(stack, {
						width: width,
						col: lineAsker ? f.indent : col + pendingSpace + flatWidth,
						exactCol: (opensDelimiterAlone(breakDoc) || lineAsker)
						&& rendersAsMeasured(flatDoc, false, col + pendingSpace + flatWidth),
						groupAsker: false,
						lineEnd: lineAsker ? f.indent + flatTokenWidthOfRestStack(stack) : null,
						glue: lineAsker ? col + pendingSpace + flatWidth - f.indent : null
					});
					final fullLineCrosses: Bool = col + effPending + flatWidth + restWidth >= fireAt;
					// ω-collapse-commit: record the open/glued decision at
					// this node's true render column for the Doc→Doc pass.
					// Keyed by node identity (enum `==` is reference equality
					// on JS — see CollapsePass). `ObjectMap` rejects enum
					// keys (`K:{}` constraint), so a side list is used.
					//
					// For a collapse-candidate paren (`breakDoc` carries a
					// `CollapseProbe`), the recorded `crosses` (= "this paren
					// commits to open") is GATED by operator class:
					//  - opAddSub inner (probe wraps `HardFlatten`) → open
					//    iff `fullLineCrosses` (unconditional once the line
					//    overflows — fork `collapseInnerChainBreaks` owns the
					//    content even past width: the anchor's 117-wide inner
					//    opens at 120 even though it won't fit at the deeper
					//    indent).
					//  - opBool / ternary inner (probe wraps the plain inner)
					//    → open iff `fullLineCrosses` AND the inner rendered
					//    FLAT fits at the paren's continuation indent
					//    (`f.indent + flatWidth(inner) < n`). When the
					//    inner can't be made a single fitting line, opening
					//    the paren does not help (the fork keeps the paren
					//    glued and lets the inner chain break one-per-line at
					//    its own indent — issue_187's nested `((Y)||(Z))`,
					//    ternary_nested). This is the anyparse analogue of the
					//    fork's fit-gated `tryCollapseBreakBefore`.
					// The same operator-class gate drives BOTH the captured
					// decision AND the live render's open/glue: a candidate
					// paren whose opBool/ternary inner cannot be made a
					// fitting flat line must STAY GLUED in the emitted output
					// too (otherwise the final render would open it via the
					// raw `fullLineCrosses`, producing the `(\n inner` shape
					// the fork rejects — issue_187 nested / ternary_nested).
					// For a non-candidate `IfFullLineExceeds` (no
					// `CollapseProbe`) `collapseParenCommitsOpen` returns the
					// raw `fullLineCrosses`, so this is byte-identical to the
					// pre-slice behaviour off the collapse path.
					final commits: Bool = collapseParenCommitsOpen(breakDoc, fullLineCrosses, f.indent, n, stack);
					decisions?.push({ node: f.doc, crosses: commits });
					final pushMode: Mode = commits ? MBreak : f.mode;
					stack.push(new Frame(f.indent, pushMode, commits ? breakDoc : flatDoc));
				}
			case IfNaturalFirstLineExceeds(_, _, _), IfNaturalFirstLineExceedsWithRest(_, _, _), IfNaturalFirstLineFitsOpenDelim(_, _, _),
				IfArrowContinuationFits(_, _, _, _, _), IfArrowContinuationFitsWithRest(_, _, _, _, _), IfIndentWidthExceeds(_, _, _, _),
				IfGluedFirstLineExceeds(_, _, _, _), IfTrailingCommentOverflows(_, _, _, _, _):
				// Natural-shape family — inner Groups resolve by their own
				// `fitsFlat` (or a precomputed arrow width). Delegated to the
				// static `pushNaturalBranch`.
				pushNaturalBranch(f, stack, col, width);
			case _:
				// Unreachable: `render` routes only the `If*` ctors here and every one
				// has an arm above. Same contract as `pushFlatWidthBranch`'s
				// tail — falling through would push no frame and silently delete the
				// node's subtree from the output, so an unrouted ctor throws instead.
				throw 'pushExceedsBranch: unrouted probe ctor ${f.doc.getName()}';
		}
	}

	/**
	 * Resolve and push the structural / descend arms of `render`'s dispatch
	 * switch — every `Doc` ctor that contributes no scalar layout mutation,
	 * only pushing the next frame(s) onto `stack` (reading `col`/`width`/`f`).
	 * Extracted verbatim from `render` — see each arm comment for the per-ctor
	 * semantic. Mutates no scalar accumulator (invariant #1).
	 *
	 * `pendingSpace` is the width of an un-flushed `OptSpace` sitting before this
	 * frame (see `RenderCtx.pendingOptSpace`) — it is NOT yet in `col` but lands
	 * on the same physical line. Consumed only by the `GroupWithRestProbe` arm;
	 * every other arm here is column-agnostic or keeps the plain `Group` budget.
	 */
	private static function pushStructural(
		f: Frame, stack: Array<Frame>, col: Int, pendingSpace: Int, width: Int,
		decisions: Null<Array<{ node: Doc, crosses: Bool, ?indent: Int }>>
	): Void {
		switch (f.doc) {
			case Nest(n, inner):
				// Indent only matters when observed (i.e. on a hardline
				// in MBreak mode). Skip the bump in MFlat — otherwise a
				// nested Group inside a flat outer Group breaks at the
				// wrong indent (outer-flat-Nest + inner-Nest stacks).
				// haxe-formatter's chained-FitLine layout
				// (`for (...) if (...)\n\t\tbody;`) requires inner-only
				// indent; canonical Wadler cumulative nesting gives
				// outer+inner instead.
				final nextIndent: Int = f.mode == MBreak ? f.indent + n : f.indent;
				stack.push(new Frame(nextIndent, f.mode, inner, f.forceFlat, f.hardFlat));
			case Concat(items):
				var i: Int = items.length;
				while (--i >= 0) stack.push(new Frame(f.indent, f.mode, items[i], f.forceFlat, f.hardFlat));
			case Group(inner), BodyGroup(inner):
				// Force-flat (slice B): skip `fitsFlat` entirely and push
				// the inner as MFlat with `forceFlat=true` propagated.
				// The `Flatten` region committed to flat for the whole
				// subtree at entry — local fit measurement is moot here.
				// `hardFlat` rides along so an inner `WrapBoundary` keeps
				// the force-flat region (HardFlatten semantic).
				if (f.forceFlat)
					stack.push(new Frame(f.indent, MFlat, inner, true, f.hardFlat));
				else if (fitsFlat(width - col, f.indent, inner))
					stack.push(new Frame(f.indent, MFlat, inner));
				else
					stack.push(new Frame(f.indent, MBreak, inner));
			case GroupWithRestProbe(inner, yieldsToRest):
				// ω-group-rest-probe: Group variant whose fit decision
				// subtracts `flatTokenWidthOfRestStack(stack)` from the
				// budget — same-line content emitted AFTER this Group by
				// parent frames is considered before committing to MFlat.
				// Mirrors fork's `wrapFillLine2AfterLast` `lengthAfter`
				// bias: when significant content trails on the same line
				// (e.g. typedef LHS typeParams followed by ` = RhsType<…>;`
				// on the same line), prefer MBreak over MFlat so the
				// trailing content has room. Sister to `IfLineExceeds`
				// rest-of-stack lookahead — same walker, different
				// consumer (Group-style fit instead of explicit branch).
				// ω-ternary-decl-init-pending-space: `pendingSpace` restores an
				// un-flushed `OptSpace` that PRECEDES this Group (the ` ` after
				// `=` in `final x:T = cond ? a : b;`, emitted by the
				// declaration's assign glue). It is not yet in `col` but lands
				// on the flat line before the Group, so without it the probe
				// under-counts the physical line by one and a declaration whose
				// initializer ternary sits at exactly maxLineLength + 1 stays
				// glued while the fork wraps it. Same convention as
				// `pushExceedsBranch`'s `effPending`.
				// UNGATED, unlike that sister: `IfFullLineExceeds` carries two
				// calibrations (`n == width` vs the paren-open `n == width + 1`)
				// and only the latter wants the pending space, so it needs the
				// `n > width` discriminator. This ctor has no such split — every
				// producer (`BinaryChainEmit`'s ternary-rest-aware pivot and
				// `WrapList.groupOrRestProbe`, i.e. every `@:fmt(groupRestProbe)`
				// Star: type-param lists, fn signatures, `Call` args, …) probes
				// against the same `width` and is by definition calibrated to the
				// FULL physical line — it already subtracts the trailing `;` / `,`,
				// so the leading pending space belongs to the same measurement.
				// Verified no output flip beyond the target shape: `fmt --list`
				// over anyparse `src`+`test` and over the whole client tree moves only
				// the two `maxLineLength + 1` ternary declarations.
				//
				// The rest ends where a later construct on the line breaks BY
				// ITSELF (`siblingRestStep`): one whose content does not fit flat
				// even from the column it reaches once this group breaks. Such a
				// construct breaks whatever this group does, so only its head up to
				// its own opening break rides this line — the object literal after
				// `final x:{ … } = {`, whose `{` is the line's last token in either
				// layout. Its flat width is not this group's to pay for. A
				// construct that would fit after this group breaks is still
				// measured flat: its break is the one this group's break buys. The
				// predictions run from `min(col, f.indent)`, a lower bound of where
				// the rest starts in BOTH layouts (flat: past `col`; broken: the
				// closing line sits at the group's indent, its closer run ahead
				// of the rest: `DocMeasure.brokenCloseRun`), so each "does not fit"
				// holds for the flat layout as well and the line this group keeps
				// flat is never wider than the limit.
				//
				// A group that yields to its rest and fits by itself asks once more
				// from the column its FLAT layout leaves the rest at: a construct
				// that does not fit from there breaks by itself when this group
				// stays flat, so the rest ends at that break and the group keeps
				// its line. Each verdict of that walk is taken at the flat layout's
				// own column, so the line kept is within the limit. The group it
				// keeps is flat as a WHOLE: a rest-aware group nested in it would
				// ask the old way and take the very break this one just yielded.
				if (f.forceFlat) {
					stack.push(new Frame(f.indent, MFlat, inner, true, f.hardFlat));
				} else {
					inline function restFrom(restCol: Int, flatAsker: Bool): Int return flatTokenWidthOfRestStack(stack, {
						width: width,
						col: restCol,
						exactCol: true,
						groupAsker: true,
						flatAsker: flatAsker
					});
					final own: Int = width - col - pendingSpace;
					final restW: Int = restFrom((f.indent < col ? f.indent : col) + DocMeasure.brokenCloseRun(inner), false);
					final flat: Bool = fitsFlat(own - restW, f.indent, inner);
					var whole: Bool = false;
					if (!flat && yieldsToRest == true && fitsFlat(own, f.indent, inner)) {
						final flatRest: Int = restFrom(col + pendingSpace + DocMeasure.flatTokenWidth(inner), true);
						whole = fitsFlat(own - flatRest, f.indent, inner);
					}
					stack.push(whole ? new Frame(f.indent, MFlat, inner, true, true) : new Frame(f.indent, flat ? MFlat : MBreak, inner));
				}
			case Flatten(inner):
				// ω-force-flat-engine slice B: enter force-flat region.
				// Push `inner` with `MFlat` mode and `forceFlat=true` so
				// every descendant Group/IfBreak/Fill/etc. follows the
				// flat dispatch path until a `WrapBoundary` resets the
				// flag (or the subtree drains). Nested `Flatten` is a
				// no-op — pushing `forceFlat=true` when already `true`
				// is idempotent. Note: no emitter constructs `Flatten`
				// yet (slice D opt-in); this arm is exercise-tested
				// only after slice C/D land.
				stack.push(new Frame(f.indent, MFlat, inner, true, f.hardFlat));
			case WrapBoundary(inner):
				// ω-force-flat-engine slice B: reset force-flat — UNLESS
				// inside a `HardFlatten` region (`f.hardFlat`). Push
				// `inner` with the enclosing frame's mode preserved and
				// `forceFlat=false` so nested wrap-cascade outputs
				// evaluate their own conditions independently inside a
				// parent's force-flat region. When the enclosing context
				// did NOT have force-flat active, this is a no-op pass-
				// through (same shape as the prior slice-A arm).
				//
				// ω-hardflatten: when `f.hardFlat` is set the enclosing
				// region is a `HardFlatten` — its "the opened paren owns
				// its content, flatten unconditionally" semantic must
				// survive this boundary. Keep `forceFlat=true` and
				// `hardFlat=true` (mode pinned MFlat) so an inner chain's
				// `WrapBoundary(Group(IfBreak))` stays flat rather than
				// re-floating to its own fit (mirror fork's
				// `collapseInnerChainBreaks`).
				if (f.hardFlat) {
					stack.push(new Frame(f.indent, MFlat, inner, true, true));
				} else {
					// Escaping an active force-flat region (`f.forceFlat`
					// set by an enclosing `Flatten`, which pins mode MFlat):
					// restore `MBreak`. Past the boundary the inner content
					// re-decides its own layout — an inner Group re-resolves
					// flat via its own `fitsFlat`, so fitting content does
					// NOT break, but raw unconditional hardlines the inner
					// emits (e.g. an anon-struct TYPE field-list forced one-
					// per-line by its count rule, nested inside the
					// `Array<…>` type-param `Flatten`) now render in break
					// mode — their `Nest` observes the indent bump
					// (`f.indent + n`) instead of being skipped in MFlat, so
					// the field lands at the correct statement-relative
					// indent rather than the unbumped base (write was non-
					// idempotent: a re-write sees genuinely multiline source
					// and resolves MBreak, indenting correctly). Mirrors the
					// brk-side `MBreak` force the `If*Exceeds` arms already
					// apply for this "forced hardline under an enclosing
					// MFlat from a `Flatten`/`WrapBoundary`" case. When
					// `f.forceFlat` was already false (no enclosing force-
					// flat — the no-op pass-through), preserve `f.mode`.
					final boundaryMode: Mode = f.forceFlat ? MBreak : f.mode;
					stack.push(new Frame(f.indent, boundaryMode, inner, false, false));
				}
			case HardFlatten(inner):
				// ω-hardflatten: enter a force-flat region whose
				// `forceFlat` survives every inner `WrapBoundary`. Push
				// `inner` MFlat with `forceFlat=true` AND `hardFlat=true`
				// so the `WrapBoundary` arm above keeps the region instead
				// of resetting. This is the anyparse analogue of fork's
				// `collapseInnerChainBreaks` (the unconditional inner
				// opAddSub-chain flatten once an expression paren opens).
				stack.push(new Frame(f.indent, MFlat, inner, true, true));
			case CollapseProbe(inner):
				// ω-collapse-probe (increment-2): pure render pass-through.
				// Marks an expression-paren collapse-candidate open branch
				// for `CollapsePass` WITHOUT altering layout — `inner` is
				// pushed with the enclosing frame's mode and flags
				// unchanged, so a marked opBool/ternary inner keeps its own
				// wrap cascade (no force-flat) while a marked opAddSub inner
				// carries its `HardFlatten` underneath. The marker exists
				// solely so `CollapsePass.isCandidate` can recognise the
				// paren and commit the enclosing chain to glued (mirror
				// fork `collapseChainBreaksAfter`) regardless of operator
				// class. Transparent to every Doc walker.
				stack.push(new Frame(f.indent, f.mode, inner, f.forceFlat, f.hardFlat));
			case LeadingBreak(n, inner):
				// The one walker that renders the break: a hardline, then `inner` one `n` deeper,
				// in break mode as the `Nest` it stands for requires. A force-flat region has no
				// breaks, so there it is its content alone. The measure render records that the
				// break was taken, which is what resolves the `BreakCommit` around it.
				if (!f.forceFlat) decisions?.push({ node: f.doc, crosses: true });
				stack.push(
					f.forceFlat
						? new Frame(f.indent, f.mode, inner, true, f.hardFlat)
						: new Frame(f.indent, MBreak, Nest(n, Concat([Line('\n'), inner])))
				);
			case BreakMark(inner, _):
				// The break side of a width decision, rendered: the measure render records it, which resolves
				// the `BreakCommit` named by the same token. Renders `inner`, in the frame's own mode.
				if (!f.forceFlat) decisions?.push({ node: f.doc, crosses: true });
				stack.push(new Frame(f.indent, f.mode, inner, f.forceFlat, f.hardFlat));
			case BreakCommit(_, flat):
				// Unresolved only inside the measure render, which lays the construct out as it stands.
				stack.push(new Frame(f.indent, f.mode, flat, f.forceFlat, f.hardFlat));
			case _:
		}
	}

	/** A `LineSpan` node: `begin` records the lines written; the read takes `left` when more have been, a forced-flat frame never. */
	private static function pushLineSpan(ctx: RenderCtx, f: Frame, stack: Array<Frame>, width: Int, left: Doc, same: Doc): Void {
		final written: Int = ctx.lineCount + ctx.textLineEnds.length;
		if (LineSpan.isBegin(width)) {
			ctx.spanStart = written;
			return;
		}
		if (f.forceFlat) {
			stack.push(new Frame(f.indent, f.mode, same, true, f.hardFlat));
		} else {
			final broke: Bool = ctx.spanStart >= 0 && written > ctx.spanStart;
			stack.push(new Frame(f.indent, broke ? MBreak : f.mode, broke ? left : same));
		}
	}

	/**
	 * Resolve and push a `Fill` family node (`Fill` / `FillWithRestProbe` /
	 * `FillBreakAfterWrap`) onto `stack`. Reads `f` and the current physical
	 * `lineCount` (for the break-after-wrap snapshot); writes only `stack`.
	 * Extracted verbatim from `render`'s dispatch switch — mutates no scalar
	 * accumulator (invariant #1).
	 */
	private static function pushFill(f: Frame, stack: Array<Frame>, lineCount: Int): Void {
		switch (f.doc) {
			case Fill(items, sep, tailReserveOpt), FillWithRestProbe(items, sep, tailReserveOpt),
				FillBreakAfterWrap(items, sep, tailReserveOpt):
				// Shared arm: identical entry shape for all three ctors. The
				// rest-probe semantic lives in FillCont resumption (see
				// top of dispatch loop) — we just tag the FillCont frame
				// with the originating ctor's `restProbe` flag. The
				// force-flat / all-flat branches don't care which ctor
				// produced them — items collapse to a flat sep-joined
				// emit either way.
				final restProbe: Bool = switch f.doc {
					case FillWithRestProbe(_, _, _): true;
					case _: false;
				};
				if (items.length == 0) {
					// nothing
				} else if (f.forceFlat || f.mode == MFlat) {
					// All-flat: items joined by sep flat; reverse-push for
					// natural left-to-right pop order. Force-flat (slice B)
					// routes here too — items + sep propagate `forceFlat`
					// so nested wrap markers inside an item stay collapsed.
					var k: Int = items.length;
					while (k > 0) {
						k--;
						stack.push(new Frame(f.indent, MFlat, items[k], f.forceFlat, f.hardFlat));
						if (k > 0) stack.push(new Frame(f.indent, MFlat, sep, f.forceFlat, f.hardFlat));
					}
				} else {
					// Per-item fill: push items[0] first, then a FillCont
					// that resumes for items[1..] once item[0]'s frames
					// have drained and `col` reflects the post-item[0]
					// pen position. `tailReserve` (cols of post-Fill
					// same-line content; default 0) rides the FillCont
					// frame and tightens the per-item-fit budget on
					// each subsequent probe — see Fill case at the top
					// of the dispatch loop.
					final tailReserve: Int = tailReserveOpt ?? 0;
					// ω-fill-break-after-wrap: opt-in via the
					// `FillBreakAfterWrap` ctor only. When set, snapshot the
					// current physical-line count as the line where items[0]
					// starts; the continuation frame compares it on resume to
					// detect a self-wrapped item[0] and force the follower to
					// break. Plain `Fill` / `FillWithRestProbe` pass `-1`
					// (disabled) so every existing call-site stays byte-
					// identical. Disabled for force-flat (no breaks possible).
					final breakAfterWrap: Bool = switch f.doc {
						case FillBreakAfterWrap(_, _, _): true;
						case _: false;
					};
					if (items.length > 1)
						stack.push(Frame.fillCont(
							f.indent, items, 1, sep, tailReserve, f.forceFlat, restProbe, f.hardFlat,
							breakAfterWrap && !f.forceFlat ? lineCount : -1
						));
					stack.push(new Frame(f.indent, MBreak, items[0], f.forceFlat, f.hardFlat));
				}
			case _:
		}
	}

	/**
	 * Resolve and push a collapse-probe marker (`CollapseAddProbe` /
	 * `CollapseBoolProbe` / `CollapseChainProbe`) onto `stack`. Pure render
	 * pass-through: pushes `inner` with the frame's mode/flags unchanged and,
	 * in the measure-only pass (`decisions != null`), records the break-mode
	 * decision keyed by node identity. Reads `f`/`col`/`decisions`; writes
	 * `decisions`/`stack`. Extracted verbatim from `render` — mutates no
	 * scalar accumulator (invariant #1).
	 */
	private static function pushCollapseProbe(
		f: Frame, stack: Array<Frame>, col: Int, decisions: Null<Array<{ node: Doc, crosses: Bool, ?indent: Int }>>
	): Void {
		switch (f.doc) {
			case CollapseAddProbe(inner):
				// ω-unwrap-add-ops (inverse CollapsePass): an inner opAddSub
				// chain's BROKEN shape, reached ONLY when that chain's own
				// `IfBreak` picked `brk` — so arriving here means the inner
				// add-chain broke. Pure render pass-through (no layout effect),
				// EXACTLY like `CollapseProbe`. In the measure-only pass
				// (`decisions != null`) record the break-mode fact keyed by node
				// identity: `crosses = f.mode == MBreak` ("inner add-chain broke
				// in a break context"). `CollapsePass` reads this PLUS the
				// enclosing-chain-broke fact and rewrites this marker to
				// `HardFlatten(inner)` only inside a broken outer chain;
				// otherwise it unwraps to bare `inner` (byte-inert). On the
				// real emit pass (`decisions == null`) this never collapses on
				// its own — the marker is always already rewritten away by
				// `CollapsePass.run` before render, so reaching it here in the
				// emit pass is a defensive pass-through.
				//
				// ω-opadd-head-break-remeasure: also record `f.indent` — the
				// COLUMN the add-tail renders at (the chain's continuation
				// indent). `CollapsePass` uses it for an O(1) order-dependent
				// re-measure: keep the tail glued-flat on the continuation iff
				// it fits at this captured indent (mirror the forward
				// `collapseParenCommitsOpen` fit gate). Optional field — the
				// forward `IfFullLineExceeds` push sites leave it null.
				decisions?.push({ node: f.doc, crosses: f.mode == MBreak, indent: f.indent });
				stack.push(new Frame(f.indent, f.mode, inner, f.forceFlat, f.hardFlat));
			case CollapseBoolProbe(inner):
				// ω-opbool-reeval-after-callparam (CollapsePass increment 2): an
				// opBool chain's operator-TRAILING FillLine shape emitted inside a
				// cond-wrap context. Pure render pass-through (no layout effect),
				// EXACTLY like `CollapseAddProbe`. In the measure-only pass
				// (`decisions != null`) record the break-mode fact (`crosses =
				// f.mode == MBreak` — the chain wrapped) AND the ACTUAL VISUAL
				// COLUMN the chain starts at (`indent = col`, NOT `f.indent` —
				// the fork's `calcLineLength` call-overflow test needs the real
				// column where the first operand begins, e.g. after `if (`).
				// `CollapsePass` reads the decision, walks the trailing FillLine's
				// operands, and flips the chain to operator-LEADING only when a
				// contained call operand overflows at its flat position (mirror
				// fork `reEvaluateOpBoolAfterCallParam`). On the real emit pass
				// (`decisions == null`) the marker is always already rewritten away
				// by `CollapsePass.run` before render — reaching it here is a
				// defensive pass-through.
				decisions?.push({ node: f.doc, crosses: f.mode == MBreak, indent: col });
				stack.push(new Frame(f.indent, f.mode, inner, f.forceFlat, f.hardFlat));
			case CollapseChainProbe(inner):
				// ω-methodchain-reeval-after-callparam (CollapsePass increment 3,
				// subroot-E): a method-chain `IfFullLineExceeds(w, dotBreak, glued)`
				// tagged for the re-glue re-measure. Pure render pass-through (no
				// layout effect), EXACTLY like `CollapseBoolProbe`. In the
				// measure-only pass (`decisions != null`) record the ACTUAL VISUAL
				// COLUMN the marker sits at (`indent = col`, NOT `f.indent` — the
				// glued-first-line fit test needs the real column the chain tail is
				// measured against). Since ω-methodchain-all-or-nothing that column
				// is where the chain RECEIVER ENDS, not where it starts: `emit`
				// emits `Concat([receiver, <tagged decision>])`, so the pen has
				// already crossed the receiver when this frame is reached — which is
				// exactly why `CollapsePass.gluedFirstLineWidth` no longer adds the
				// receiver's own width. `CollapsePass.rewriteChainProbe` reads that
				// column and strips the chain dot-break (re-glues) when the full
				// glued flat overflows but the glued first line (last call's args
				// broken) fits at `col` — mirror fork
				// `reEvaluateMethodChainAfterCallParam`.
				if (decisions != null) {
					decisions.push({ node: f.doc, crosses: f.mode == MBreak, indent: col });
					// Sister entry keyed by the SAME probe node with `crosses ==
					// false` (`capturedIndent` requires `crosses`, so the two
					// probe-keyed entries never collide): the FRAME indent — the
					// base the dot-break shape's `Nest` is relative to.
					// `rewriteChainProbe` re-measures the last segment's own
					// continuation line against it (the visual `col` above
					// over-estimates a mid-line chain start). NOT keyed by `inner`
					// — the inner `IfFullLineExceeds` records its OWN decision
					// entry AFTER this one, and a find-first sister on the same
					// key would mask it for `opens()` (an isCandidate inner whose
					// dot-break branch embeds a `CollapseProbe` region).
					decisions.push({ node: f.doc, crosses: false, indent: f.indent });
				}
				stack.push(new Frame(f.indent, f.mode, inner, f.forceFlat, f.hardFlat));
			case _:
		}
	}

	/**
	 * Flush a pending `OptSpace` into `ctx.buf` at the current pen, first
	 * flushing any pending indent. A no-op when nothing is pending.
	 */
	private static function flushOptSpace(ctx: RenderCtx): Void {
		// Captured, not re-read: a field does not stay narrowed across the call
		// below, and Strict is right to say so.
		final space: Null<String> = ctx.pendingOptSpace;
		if (space == null) return;
		// A held trailing blank run was emitted BEFORE this optional space, so it
		// has to reach the buffer first. Every path that commits an optional space
		// goes through here, which is what keeps the two slots ordered without each
		// caller knowing about both.
		commitTrailBlank(ctx, space);
		if (ctx.pendingIndent >= 0) {
			writeIndent(ctx.buf, ctx.pendingIndent, ctx.indentChar, ctx.tabWidth);
			ctx.pendingIndent = -1;
		}
		ctx.buf.add(space);
		ctx.col += space.length;
		ctx.pendingOptSpace = null;
		ctx.lastEmit = Other;
	}

	/**
	 * Commit — or drop — the blank run held back from the last non-verbatim
	 * `Text`, deciding by `next`: the bytes about to follow it.
	 *
	 * `next` opening with a newline ENDS the line the run sits on, so the run
	 * goes, exactly as it goes at the four sites that write `ctx.lineEnd`.
	 * Keeping that test here rather than at each caller is what stops a fifth
	 * line end being invented without it: a flat `Line('\n')` emits its own
	 * newline as ordinary text, and a conditional-compilation splice arrives
	 * as a `Text` that opens with one. Anything else puts the bytes back
	 * exactly where they were.
	 *
	 * A caller that appends NOTHING must not call this at all — the run stays
	 * held for the next break to decide.
	 *
	 * The indent flush mirrors `flushOptSpace`: a run held from a leaf that
	 * committed no visible body (an all-blank `Text`) leaves `pendingIndent`
	 * standing, so the indent still has to precede these bytes.
	 */
	private static function commitTrailBlank(ctx: RenderCtx, next: String): Void {
		final held: Null<String> = ctx.pendingTrailBlank;
		if (held == null) return;
		ctx.pendingTrailBlank = null;
		if (next.fastCodeAt(0) == '\n'.code) return;
		if (ctx.pendingIndent >= 0) {
			writeIndent(ctx.buf, ctx.pendingIndent, ctx.indentChar, ctx.tabWidth);
			ctx.pendingIndent = -1;
		}
		ctx.buf.add(held);
	}

	/**
	 * Commit one real line break to `buf` and re-open the next line at `indent`.
	 *
	 * The one place a layout newline is written. Every caller has already decided that a
	 * break happens here — the decision is theirs, the bookkeeping is this helper's, and
	 * before it existed the same run of statements stood four times
	 * (`flushPendingHardline`, `emitLine`'s break arm, and both opt-hardline ctors in
	 * `emitOptHardline`), which is how a change to one of them could silently miss the
	 * other three.
	 *
	 * Not `inline` — eight statements, and its three neighbours on this path
	 * (`flushOptSpace`, `commitTrailBlank`, `flushPendingHardline`) are not either; keeping it here,
	 * beside the callers, is worth more than folding four calls.
	 *
	 * Order is load-bearing. The held trailing blank run is dropped FIRST — a break is
	 * exactly what would strand it. The `trailingWhitespace` indent is written BEFORE the
	 * line end because that setting asks for the indent of the line being CLOSED, not of
	 * the one being opened. `verbatim` records the offset the line end lands on, so it is
	 * read after that indent and before the append (`textLineEnds` must stay ascending,
	 * which it is by construction: `buf` only grows and this is the last read before the
	 * append). Only `emitLine` passes it true — a break the RENDERER chose is a layout
	 * decision, not a byte of the program, and `capConsecutiveBlanks` must still count it.
	 */
	private static function breakLine(ctx: RenderCtx, indent: Int, verbatim: Bool): Void {
		ctx.pendingTrailBlank = null;
		if (ctx.trailingWhitespace && ctx.pendingIndent >= 0) writeIndent(ctx.buf, ctx.pendingIndent, ctx.indentChar, ctx.tabWidth);
		if (verbatim) ctx.textLineEnds.push(ctx.buf.length);
		ctx.buf.add(ctx.lineEnd);
		ctx.lineCount++;
		ctx.pendingIndent = indent;
		ctx.col = indent;
		ctx.lastEmit = Hardline;
	}

	/**
	 * Flush a pending `OptHardlineSkipBeforeHardline` slot: emit `\n+indent`
	 * like a regular break-mode `Line` and drop the pending OptSpace (mirrors
	 * the break-mode-Line semantic — the optional trailing space disappears
	 * before a newline). Called at the top of every content-bearing case so
	 * the deferred hardline lands before its follower. A no-op when no slot
	 * pending. Distinct from the `drop` path (no flush, just clear) taken by
	 * incoming hardline-like emits.
	 */
	private static function flushPendingHardline(ctx: RenderCtx): Void {
		if (ctx.pendingHardline < 0) return;
		ctx.pendingOptSpace = null;
		// The newline is what follows the held blank run, so it never gets written —
		// `breakLine` drops it as its first statement, which is this deferred
		// hardline's share of the invariant.
		breakLine(ctx, ctx.pendingHardline, false);
		ctx.pendingHardline = -1;
	}

	/**
	 * Emit a `Text(s)` node into `ctx` at the current pen — applying the
	 * `ConditionalMarkerZero` / `ConditionalMarkerDecrease` fresh-line indent
	 * policies, flushing pending hardline / opt-space / indent, then the text.
	 * Mutates `ctx` (invariant #1: render-local carrier, no static state).
	 */
	private static function emitText(ctx: RenderCtx, s: String, verbatim: Bool, tag: Null<LeafTag>): Void {
		if (s.length <= 0) return;
		// ω-cond-indent-policy FixedZero: inside a
		// `ConditionalMarkerZero` scope, a fresh-line token that
		// starts with `#` is a preprocessor marker
		// (`#if`/`#elseif`/`#else`/`#end`) — flush it at column 0
		// regardless of the frame indent. Body lines (any other
		// first byte) keep their pending frame indent.
		final freshLine: Bool = ctx.lastEmit == Hardline && ctx.pendingOptSpace == null && ctx.pendingHardline < 0;
		if (ctx.markerZeroDepth > 0 && freshLine && ctx.pendingIndent > 0 && s.fastCodeAt(0) == '#'.code) ctx.pendingIndent = 0;
		// ω-cond-indent-policy AlignedDecrease: inside a
		// `ConditionalMarkerDecrease` scope, EVERY fresh-line token —
		// both `#`-markers and guarded body — is re-indented one
		// indent level shallower (clamped at column 0), shifting the
		// whole increase-style layout `-1` uniformly. Applied once
		// per physical line (gated on the fresh-line flag), so a
		// nested conditional's marker/body lines each get the single
		// uniform shift rather than per-depth.
		if (ctx.markerDecreaseDepth > 0 && freshLine && ctx.pendingIndent > 0) {
			final shifted: Int = ctx.pendingIndent - ctx.markerDecreaseUnit;
			ctx.pendingIndent = shifted > 0 ? shifted : 0;
		}
		flushPendingHardline(ctx);
		// Syntax carries its separator space INSIDE the token (`', '`, `': '`,
		// `'return '`, `'macro '`), so the only place that can stop such a space
		// from reaching a line end is here, where the run is still un-committed.
		// Verbatim content — a comment body's own trailing tab — is written whole:
		// the writer reproduces it, it is not the writer's to trim.
		final bodyEnd: Int = verbatim ? s.length : trailBlankStart(s);
		if (bodyEnd > 0) {
			commitTrailBlank(ctx, s);
			flushOptSpace(ctx);
			if (ctx.pendingIndent >= 0) {
				writeIndent(ctx.buf, ctx.pendingIndent, ctx.indentChar, ctx.tabWidth);
				ctx.pendingIndent = -1;
			}
			final body: String = bodyEnd == s.length ? s : s.substring(0, bodyEnd);
			// BEFORE the append, so the offsets are the ones `body` is about to land on.
			recordTextLineEnds(ctx, body);
			ctx.buf.add(body);
		} else {
			final pending: Null<String> = ctx.pendingOptSpace;
			if (pending != null) {
				// An all-blank leaf commits nothing, so a pending optional space would
				// be stranded AFTER the run it precedes. Fold it into the run instead
				// and charge its width here, which is what `flushOptSpace` would have
				// done — the two slots stay one ordered sequence and `col` is unmoved.
				ctx.pendingTrailBlank = (ctx.pendingTrailBlank ?? '') + pending;
				ctx.col += pending.length;
				ctx.pendingOptSpace = null;
			}
		}
		if (bodyEnd < s.length) ctx.pendingTrailBlank = (ctx.pendingTrailBlank ?? '') + s.substring(bodyEnd);
		ctx.col += s.length;
		// The renderer's own last byte: an open the tag names, unless a blank was written after it.
		ctx.lastEmit = lastEmitOf(s, tag);
	}

	/**
	 * Emit a `Line(flat)` node into `ctx`. In flat mode (force-flat or
	 * `MFlat`) the line collapses to its `flat` replacement; in break mode it
	 * becomes a real `\n+indent`, dropping any pending OptSpace and forward
	 * hardline. Mutates `ctx`.
	 *
	 * `verbatim` marks a break the AUTHOR wrote inside content the writer only
	 * reproduces — a block comment's interior. Both arms then record the line
	 * end's buffer offset in `ctx.textLineEnds`, which is the sole thing the flag
	 * does: `capConsecutiveBlanks` never counts such a line end into a blank run
	 * and never deletes it. See the `Line` ctor doc in `Doc` for the mark set.
	 */
	private static function emitLine(ctx: RenderCtx, f: Frame, flat: String, verbatim: Bool): Void {
		if (f.forceFlat || f.mode == MFlat) {
			// A soft gap laid flat is the same gap as a blank `Text` (a fill's separator after an element that closes on
			// a line comment): the pending hardline swallows it.
			if (flat.length > 0 && absorbedByPendingHardline(ctx, flat, verbatim)) return;
			flushPendingHardline(ctx);
			// Zero-width flat text writes nothing, so a run held before it stays
			// held for the next break to decide — but a pending optional space
			// still commits it, because `flushOptSpace` goes through the same
			// helper. A flat `Line('\n')` lands here too, and `commitTrailBlank`
			// is what recognises its own text as a line end.
			if (flat.length > 0) commitTrailBlank(ctx, flat);
			flushOptSpace(ctx);
			if (flat.length > 0 && ctx.pendingIndent >= 0) {
				writeIndent(ctx.buf, ctx.pendingIndent, ctx.indentChar, ctx.tabWidth);
				ctx.pendingIndent = -1;
			}
			// A verbatim break in flat mode still writes its own text, and that
			// text can BE the line end — record it before the append, on the same
			// terms as `emitText`'s content newlines.
			if (verbatim) recordTextLineEnds(ctx, flat);
			ctx.buf.add(flat);
			ctx.col += flat.length;
			// A soft separator is an untagged leaf: it leaves no delimited run open.
			if (flat.length > 0) ctx.lastEmit = Other;
		} else {
			// Break-mode hardline: drop pending OptSpace so the
			// lead's optional trailing space disappears before
			// the newline (no `var x = \n{...}` artifact). Also
			// drop any pending `OptHardlineSkipBeforeHardline`
			// (collision: the deferred hardline's reason for
			// existing — "fire unless next is hardline" — fails
			// here because we ARE that hardline).
			ctx.pendingOptSpace = null;
			if (ctx.pendingHardline >= 0) ctx.pendingHardline = -1;
			// `verbatim` — the break IS the token's own byte, so `breakLine` records its
			// offset in `textLineEnds` and `capConsecutiveBlanks` will not read it as a
			// blank line the renderer produced.
			breakLine(ctx, f.indent, verbatim);
		}
	}

	/**
	 * Emit the break-mode optional-hardline ctors `OptHardline` /
	 * `OptHardlineSkipAtOpenDelim` into `ctx` — collision-dropping against a
	 * prior hardline (or, for the open-delim variant, a prior open delim) and
	 * collapsing entirely inside a force-flat region. Mutates `ctx`.
	 */
	private static function emitOptHardline(ctx: RenderCtx, f: Frame): Void {
		switch (f.doc) {
			case OptHardline:
				// Optional break-mode hardline: drop if the previous
				// emit was already a `\n` (collision with sibling
				// hardline at the same insertion point), otherwise
				// emit `\n` + indent like a regular break-mode `Line`.
				// Both branches clear `pendingOptSpace` to mirror
				// real-hardline semantics. Even when dropped, update
				// `pendingIndent` to this node's own indent — the
				// dropping emitter is the "inner" one and its indent
				// is more specific (e.g. objectLit's leftCurly Next
				// inside a wrap-engine-driven multi-arg list).
				//
				// Drop any pending `OptHardlineSkipBeforeHardline`
				// (collision: incoming hardline-like emit clears the
				// deferred forward-looking hardline without write).
				//
				// Force-flat (slice B): inside a `Flatten(...)` region,
				// every optional hardline is collapsed — `pendingOptSpace`
				// is cleared (mirror real-hardline) but no `\n` is
				// emitted and `pendingIndent`/`col`/`lastEmit` stay put.
				ctx.pendingOptSpace = null;
				if (ctx.pendingHardline >= 0) ctx.pendingHardline = -1;
				if (f.forceFlat) {
					// drop entirely
				} else if (ctx.lastEmit == Hardline) {
					ctx.pendingIndent = f.indent;
					ctx.col = f.indent;
				} else {
					// Only the arm that actually writes `\n` drops the held blank
					// run; the two dropping arms above emit nothing, so a space
					// between two texts they sit between must survive. `breakLine`
					// drops it as its first statement.
					breakLine(ctx, f.indent, false);
				}
			case OptHardlineSkipAtOpenDelim:
				// Open-delim-aware leading hardline. Three branches:
				//  1. Last emit was an open delim (`(`/`[`/`{`):
				//     drop the `\n+indent` so items[0] glues to the
				//     open delim. Leave `col` and `pendingIndent`
				//     untouched — the open delim's text already set
				//     col, and the next continuation `\n` (later
				//     break-mode `Line` for items[1]) will set its
				//     own pendingIndent at frame time.
				//     `lastEmit` stays `OpenDelim` so a redundant
				//     follow-up of the same ctor (defensive case)
				//     keeps dropping.
				//  2. Last emit was a hardline: mirror `OptHardline`'s
				//     collision drop (update pendingIndent + col to
				//     the more-specific inner indent).
				//  3. Otherwise: emit `\n+indent` like a regular
				//     break-mode `Line`. Used by chain shapes for
				//     the leading `\n` before items[0] in
				//     outer-context cases (`dirty = chain`).
				//
				// Drop any pending `OptHardlineSkipBeforeHardline`
				// (collision: incoming hardline-like emit clears the
				// deferred forward-looking hardline without write).
				//
				// Force-flat (slice B): same drop-entirely behaviour as
				// `OptHardline` — `pendingOptSpace` cleared, no `\n`
				// emitted, surrounding state untouched.
				ctx.pendingOptSpace = null;
				if (ctx.pendingHardline >= 0) ctx.pendingHardline = -1;
				if (f.forceFlat) {
					// drop entirely
				} else switch ctx.lastEmit {
					case OpenDelim:
						// drop, leave col / pendingIndent / lastEmit as-is
					case Hardline:
						ctx.pendingIndent = f.indent;
						ctx.col = f.indent;
					case Other: breakLine(ctx, f.indent, false);
				}
			case _:
		}
	}

	/**
	 * Emit the deferred / inline optional-space ctors `OptSpace` /
	 * `OptSpaceSkipAfterHardline` / `OptHardlineSkipBeforeHardline` into `ctx`
	 * — all accumulate into the pending-space or pending-hardline slot rather
	 * than writing to `ctx.buf` directly. Mutates `ctx`.
	 */
	private static function emitOptSpaceVariants(ctx: RenderCtx, f: Frame): Void {
		switch (f.doc) {
			case OptSpace(s):
				// Defer; flushed by the next Text or in-flat Line, or
				// dropped by the next break-mode Line. Multiple
				// consecutive OptSpace nodes accumulate.
				if (s.length > 0) ctx.pendingOptSpace = ctx.pendingOptSpace == null ? s : ctx.pendingOptSpace + s;
			case OptSpaceSkipAfterHardline:
				// Inline single space, dropped when the last emitted
				// output ended with a hardline. Mirror of
				// `OptHardlineSkipAtOpenDelim`'s drop-on-state pattern
				// for the trailing-side. Pending `OptSpace` cleared on
				// drop; on emit, the space prints at the current
				// (post-flush) position via the same `pendingOptSpace`
				// channel as `OptSpace(' ')` would, so the flat-mode
				// `Line(' ')` collapse ordering still holds.
				//
				// Force-flat (slice B): inside a `Flatten(...)` region,
				// every preceding `OptHardline*` was dropped, so a
				// `Hardline` lastEmit can only carry over from OUTSIDE
				// the region. Force the space unconditionally — the
				// drop-on-state semantic is moot inside force-flat.
				ctx.pendingOptSpace = if (!f.forceFlat && ctx.lastEmit == Hardline)
					null
				else if (ctx.pendingOptSpace == null)
					' '
				else
					'${ctx.pendingOptSpace} ';
			case OptHardlineSkipBeforeHardline:
				// Forward-looking opt-hardline (ω-opthardlineskipbeforehardline):
				// defer the `\n+indent` emit to the first content-bearing
				// follower (Text, in-flat Line, flushed OptSpace*). Sister
				// to `pendingOptSpace`'s deferred pattern but for the
				// trailing-side. An incoming hardline-like emit
				// (`Line` in MBreak, `OptHardline`,
				// `OptHardlineSkipAtOpenDelim`) clears the pending slot
				// without write — collision suppression for the
				// `} // comment\n + parent-Star sep \n` double-hardline
				// case at the `trailFollowExpr` site.
				//
				// Collision among consecutive `OptHardlineSkipBeforeHardline`
				// emits: overwrite the slot with the inner ctor's indent
				// (the latter is more specific). The prior pending's
				// emit was never committed, so no buf state to roll back.
				//
				// `pendingOptSpace` is intentionally NOT cleared on entry:
				// the deferred state hasn't committed to a hardline yet,
				// so the optional space stays alive until the slot
				// flushes (which drops it as break-mode-Line does) or
				// drops (collision — the incoming hardline will clear
				// pendingOptSpace via its own path).
				//
				// Force-flat (slice B): drop entirely. Mirror
				// `OptHardline`'s force-flat arm — inside a `Flatten(...)`
				// region the deferred emit is moot (force-flat collapses
				// every optional hardline).
				if (f.forceFlat) {
					// drop entirely
				} else {
					ctx.pendingHardline = f.indent;
				}
			case _:
		}
	}

	/**
	 * Dispatch a content-emitting leaf `Doc` ctor (`Empty` / `Text` / `Line`
	 * / the `OptSpace*` and `OptHardline*` family) to its emit helper, mutating
	 * `ctx`. The structural / probe / Fill ctors are handled by the push
	 * helpers in `render` and never reach here.
	 */
	private static function emitLeaf(ctx: RenderCtx, f: Frame): Void {
		switch (f.doc) {
			case Empty:
				// nothing
			case Text(s, verbatim, tag):
				if (!absorbedByPendingHardline(ctx, s, verbatim == true)) emitText(ctx, s, verbatim == true, tag);
			case Line(flat, verbatim):
				emitLine(ctx, f, flat, verbatim == true);
			case OptSpace(_), OptSpaceSkipAfterHardline, OptHardlineSkipBeforeHardline:
				emitOptSpaceVariants(ctx, f);
			case OptHardline, OptHardlineSkipAtOpenDelim:
				emitOptHardline(ctx, f);
			case _:
		}
	}

	/**
	 * Resume a `Doc.Fill` continuation frame: decide whether `fillRest[idx]`
	 * packs onto the current line or breaks, push the item + separator frames
	 * (and the next continuation frame), reading `ctx.col`/`ctx.lineCount`.
	 * Mutates `stack` only (the per-item fit probe reads `ctx` but does not
	 * mutate its accumulators). Extracted verbatim from `render`'s fillRest
	 * block.
	 */
	private static function resumeFill(ctx: RenderCtx, f: Frame, stack: Array<Frame>, width: Int): Void {
		final fillRest: Null<Array<Doc>> = f.fillRest;
		final fillSep: Null<Doc> = f.fillSep;
		if (fillRest == null || fillSep == null) return;
		final idx: Int = f.fillIdx;
		final tailReserve: Int = f.fillTailReserve;
		if (idx >= fillRest.length) return;
		// ω-fill-break-after-wrap: the just-drained previous item
		// (`fillRest[idx - 1]`) self-wrapped when the render's
		// physical-line count advanced past the snapshot taken when
		// it started. A self-wrapped item overflowed its
		// continuation line, so fork's `lineLength` accounting would
		// push the follower onto its own line regardless of the
		// short post-wrap pen column. Force the separator to break
		// in that case, mirroring `wrapFillLine*2AfterLast`. Gated
		// on `fillLineStart >= 0` so non-opting / force-flat Fills
		// stay byte-identical via the legacy `fits` probe alone.
		final prevWrapped: Bool = f.fillLineStart >= 0 && ctx.lineCount > f.fillLineStart;
		// The same-line content after the fill, measured only where `fillItemFits` reads it.
		final restAfter: Int = f.fillLineStart >= 0 || (f.fillRestProbe && idx == fillRest.length - 1)
			? flatTokenWidthOfRestStack(stack)
			: 0;
		final fits: Bool = fillItemFits(f, ctx.col, width, restAfter, prevWrapped);
		if (idx + 1 < fillRest.length) {
			// Snapshot the line where `fillRest[idx]` STARTS: when the
			// separator breaks (`!fits`) the item begins on the next
			// physical line, so the snapshot must account for that
			// break (which hasn't been emitted yet). Disabled-mode
			// (`fillLineStart < 0`) propagates `-1`.
			final nextStart: Int = if (f.fillLineStart < 0)
				-1
			else if (fits)
				ctx.lineCount
			else
				ctx.lineCount + 1;
			stack.push(
				Frame.fillCont(f.indent, fillRest, idx + 1, fillSep, tailReserve, f.forceFlat, f.fillRestProbe, f.hardFlat, nextStart)
			);
		}
		stack.push(new Frame(f.indent, MBreak, fillRest[idx], f.forceFlat, f.hardFlat));
		stack.push(new Frame(f.indent, fits ? MFlat : MBreak, fillSep, f.forceFlat, f.hardFlat));
	}

	/**
	 * Resolve and push the flat-width `If*Exceeds` family (`IfBreak`,
	 * `IfWidthExceeds`, `IfFirstLineExceeds`, `IfLineExceeds`) onto `stack`.
	 * Each shares the `if (forceFlat) flat else { crosses; pushMode; push }`
	 * shape, differing only in the flat-token measurer feeding `crosses`.
	 * Reads `f`/`col`/`width`; writes `stack`. Extracted verbatim from
	 * `pushExceedsBranch` — mutates no scalar accumulator (invariant #1).
	 */
	private static function pushFlatWidthBranch(f: Frame, stack: Array<Frame>, col: Int, pendingSpace: Int, width: Int): Void {
		switch (f.doc) {
			case IfBreak(breakDoc, flatDoc):
				// Force-flat (slice B): always pick `flatDoc`, propagate
				// `forceFlat=true` so the chosen branch keeps the region
				// semantic for its own descendants. `hardFlat` rides along.
				final picked: Doc = f.forceFlat || f.mode == MFlat ? flatDoc : breakDoc;
				stack.push(new Frame(f.indent, f.mode, picked, f.forceFlat, f.hardFlat));
			case IfWidthExceeds(n, breakDoc, flatDoc):
				// Column-aware probe: rule fires when `col +
				// DocMeasure.flatTokenWidth(flatDoc) >= n` (matches the
				// cascade `lineLength >= n` predicate). The width
				// measurement treats forced hardlines as zero width —
				// the cascade rule asks "does the natural inline width
				// reach n", not "does the flat shape budget-fit". Plain
				// `fitsFlat` would refuse-to-flatten on any hardline
				// inside flatDoc and incorrectly always pick brk;
				// here a chain-emit shape (OPLAfterFirst, contains
				// `Line('\n')` between operands) gets its real
				// flat-token width back, so cascade rule 5
				// (`itemCount>=4`) can win over rule 2
				// (`lineLength>=140`) when the rendered chain at the
				// current column wouldn't actually overflow.
				//
				// When `col >= n` already, the rule fires regardless
				// of width — short-circuited by the `>=` comparison.
				//
				// Brk-side mode: force `MBreak`. The break shape may
				// carry hardlines + Nest that must render as `\n +
				// indent` and drop pendingOptSpace — under an enclosing
				// `MFlat` context (e.g. inside a `Flatten` whose
				// `WrapBoundary` reset `forceFlat` but did not restore
				// mode), the inner `Line('\n')` would otherwise emit a
				// bare `\n` flat string without indent. Sister-arm
				// sweep mirrors the fix at `IfLineExceeds`
				// (slice ω-iflineexceeds-brk-mode).
				//
				// Flat-side mode: preserve `f.mode`. The flat shape is
				// the inline alternative; it respects the enclosing
				// context's mode.
				if (f.forceFlat) {
					stack.push(new Frame(f.indent, f.mode, flatDoc, true, f.hardFlat));
				} else {
					final crosses: Bool = col + DocMeasure.flatTokenWidth(flatDoc) >= n;
					final pushMode: Mode = crosses ? MBreak : f.mode;
					stack.push(new Frame(f.indent, pushMode, crosses ? breakDoc : flatDoc));
				}
			case IfFirstLineExceeds(n, breakDoc, flatDoc):
				// First-line-aware probe: rule fires when `col +
				// flatTokenWidthFirstLine(flatDoc) >= n`. Differs from
				// `IfWidthExceeds` in measurement semantic — the first-
				// line walk caps at the first forced hardline inside
				// `flatDoc`, so a multi-line subtree whose first line
				// fits stays inline (this branch picks `flatDoc`) even
				// though its total flat width would exceed `n`. Used
				// by `bodyPolicyWrap`'s width-aware path: e.g. `return
				// <multi-line if-expr>` keeps the if-expr's head glued
				// to `return` when the head fits, while subsequent
				// `else` branches keep their own hardlines.
				//
				// Mode propagation matches `IfWidthExceeds` and
				// `IfLineExceeds` — brk-side forces `MBreak` so a break
				// shape carrying hardlines + Nest renders correctly under
				// an enclosing `MFlat` context; flat-side preserves
				// `f.mode` as the inline alternative.
				if (f.forceFlat) {
					stack.push(new Frame(f.indent, f.mode, flatDoc, true, f.hardFlat));
				} else {
					// A strict-`>` probe (emitted at `lineWidth + 1`) counts the un-flushed separator before it, as
					// `IfFullLineExceeds` does. An `n == width` probe keeps a column for what follows the flat form, so a first
					// line reaching `n` crosses — unless its line provably ends there, where a flat form flush at the limit fits.
					final firstLine: Int = flatTokenWidthFirstLine(flatDoc);
					final reach: Int = col + firstLine;
					final firstLineCrosses: Bool = n > width
						? reach + pendingSpace >= n
						: reach > n || (reach == n && !Frame.lineEndsAfter(stack, flatDoc, firstLine, n == width && pendingSpace == 0));
					final pushMode: Mode = firstLineCrosses ? MBreak : f.mode;
					stack.push(new Frame(f.indent, pushMode, firstLineCrosses ? breakDoc : flatDoc));
				}
			case IfResidualLineExceeds(n, _, flatDoc) if (selfBreakingBraceBody(n, flatDoc)):
				// ω-arrow-block-body-open: an `IfResidualLineExceeds` is the
				// `@:fmt(arrowBodyLineWrap)` marker of a `->` / `=>` lambda
				// body. When that body opens with `{` and breaks IMMEDIATELY
				// after it — a multi-statement block, or a `{ … }` literal
				// whose own wrap cascade already committed to breaking — it
				// terminates the head line by itself. Take the flat side: the
				// break side buys nothing there, and the probe that would pick
				// it is measuring a different line.
				//
				// `selfBreakingBraceBody` states why each of its three
				// conjuncts is load-bearing, which fixture measured the hole
				// each one closes, and why a FLAT object-literal body — or one
				// whose hardline comes later than its `{` — must keep its break.
				//
				// Break side is useless for this population: it renders
				// `Nest(cols, Concat([hardline, body]))`, i.e. it moves the
				// body's opening `{` onto its own line and pushes the whole
				// body one indent deeper. The head line already ENDED at the
				// body's own forced hardline right after `{`, so nothing gets
				// shorter — the only effect is a stranded `->` / `{` pair
				// (`.onComplete(() ->\n\t{\n\t\t…`).
				//
				// Why the shared arm below mis-fires: its predicate adds
				// `flatTokenWidthOfRestStack(stack)`, the content that would
				// ride the SAME rendered line. For a self-breaking `{` body
				// that content actually lands on the body's CLOSING line
				// (`}).onUpdate(…)`), because the body hardlines right after
				// `{`. And `flatTokenWidth(flatDoc)` is ~0 for a statement
				// block (it sits behind a `BodyGroup`, which
				// `flatTokenWidthStep` defers to width 0), so the test
				// degenerates to `col + restOfStackWidth >= n` — the
				// discriminator becomes the TRAILING chain link's argument
				// width, which says nothing about the arrow.
				//
				// Why not at lowering: the emitted
				// `WrapBoundary(IfResidualLineExceeds(…))` signature is
				// load-bearing for `WrapList.isArrowBodyMarker` (8 consumer
				// sites) — `shapeMultiArgBlockLambda` WANTS block-bodied
				// arrows to match it, and `shapeSingleArgGlue` gates on
				// `!isArrowBodyMarker`. Dropping or reshaping the marker at
				// emit time silently flips both.
				//
				// The fork applies a related exclusion:
				// `MarkWrapping.applyArrowWrapping` skips arrows whose body
				// starts with `{` (`bodyFirst.match(BrOpen)`, issue_538), and
				// `WrapList` mirrors that `{`-only test in three sibling
				// paths — `shapeSoleArrowUniform`, the close-paren shape via
				// `arrowBodyIsBlock`, and the thin-arrow bare-ident leg. This
				// arm closes the one arrow path that never got the skip, but
				// deliberately asks the STRICTER question: those three siblings
				// pick between two shapes that both keep `{` glued, whereas
				// this one decides whether a break happens at all, so a flat
				// object literal must keep its break.
				//
				// The two NATURAL-walk resolutions of this marker
				// (`naturalGluableStructural` and the natural-width walk's
				// own `IfResidualLineExceeds` arm) need no gate for the
				// population this arm claims: neither carries a rest-stack
				// term, and a statement block sits behind a `BodyGroup` that
				// `flatTokenWidth` defers to 0, so their test reduces to
				// `col >= n` — already-blown lines only. Confirmed for that
				// population rather than assumed: a long block body behind
				// `() -> {` stays cuddled at a low column. A
				// self-breaking OBJECT LITERAL body is not `BodyGroup`-
				// deferred, so those walks do see its width — which is why
				// the two conjuncts above must agree with them rather than
				// override them.
				//
				// Frame flags: `hardFlat` implies `forceFlat`, so forwarding
				// `f.forceFlat` / `f.hardFlat` reproduces BOTH pre-existing
				// flat paths byte-exactly — the `forceFlat` path pushes
				// `Frame(f.indent, f.mode, flatDoc, true, f.hardFlat)` and
				// the non-crossing path pushes
				// `Frame(f.indent, f.mode, flatDoc)` with both flags false.
				stack.push(new Frame(f.indent, f.mode, flatDoc, f.forceFlat, f.hardFlat));
			case IfResidualLineExceeds(n, breakDoc, flatDoc) if (
				!f.forceFlat && DocMeasure.flatFirstLineThroughBodyGroup(flatDoc).opensAtBreak
			):
				// A lambda body that ends its first line by opening its own construct (`x && (` an opened paren group, `f(`
				// committed open) breaks by itself; what follows lands on the construct's own lines, so only the first line
				// decides whether the body leaves the `->` line, never its whole flat width.
				final firstLineCrosses: Bool = col + DocMeasure.flatFirstLineWidthThroughBodyGroup(flatDoc) >= n;
				stack.push(new Frame(f.indent, firstLineCrosses ? MBreak : f.mode, firstLineCrosses ? breakDoc : flatDoc));
			case IfLineExceeds(n, breakDoc, flatDoc), IfResidualLineExceeds(n, breakDoc, flatDoc):
				// Line-length-aware probe: rule fires when `col +
				// DocMeasure.flatTokenWidth(flatDoc) +
				// flatTokenWidthOfRestStack(stack) >= n`. The third term
				// is a lookahead over the rendering stack from this
				// point forward, summed up to the next forced hardline
				// — captures everything that would land on the SAME
				// rendered line if the flat branch fired here. Closes
				// the Wadler-style local-Group blindspot where an inner
				// `Group(IfBreak)` decides flat even though enclosing
				// expression pushes the line past threshold.
				//
				// Brk-side mode: force `MBreak`. The break shape carries
				// hardlines + Nest that must render as `\n + indent` and
				// drop pendingOptSpace — under an enclosing `MFlat`
				// context (e.g. inside a `Flatten` whose `WrapBoundary`
				// reset `forceFlat` but did not restore mode), the inner
				// `Line('\n')` would otherwise emit a bare `\n` flat
				// string without indent. Slice ω-iflineexceeds-brk-mode.
				//
				// Flat-side mode: preserve `f.mode`. The flat shape is
				// the inline alternative; it should respect the enclosing
				// context's mode. Slice ω-iflineexceeds-infra.
				if (f.forceFlat) {
					stack.push(new Frame(f.indent, f.mode, flatDoc, true, f.hardFlat));
				} else {
					final lineCrosses: Bool = col + DocMeasure.flatTokenWidth(flatDoc) + flatTokenWidthOfRestStack(stack) >= n;
					final pushMode: Mode = lineCrosses ? MBreak : f.mode;
					stack.push(new Frame(f.indent, pushMode, lineCrosses ? breakDoc : flatDoc));
				}
			case _:
				// Unreachable: `pushExceedsBranch` routes only the five flat-width
				// probes here, and each has an arm above. A silent fall-through would
				// push NOTHING — the frame's whole subtree would vanish from the
				// output — so a new probe ctor routed here but not wired up must fail
				// loudly rather than delete code. (The compile-time net for adding a
				// `Doc` ctor sits on `render`'s own dispatch switch, which is
				// exhaustive; this guards the hand-written split BELOW it.)
				throw 'pushFlatWidthBranch: unrouted probe ctor ${f.doc.getName()}';
		}
	}

	/**
	 * Resolve and push the natural-shape `If*Exceeds` family
	 * (`IfNaturalFirstLineExceeds`, `IfNaturalFirstLineFitsOpenDelim`,
	 * `IfArrowContinuationFits`) onto `stack`. Unlike the flat-width family,
	 * these resolve inner Groups by their own `fitsFlat` (or use a precomputed
	 * arrow width) to decide glue vs break. Reads `f`/`col`/`width`; writes
	 * `stack`. Extracted verbatim from `pushExceedsBranch` — mutates no scalar
	 * accumulator (invariant #1).
	 */
	private static function pushNaturalBranch(f: Frame, stack: Array<Frame>, col: Int, width: Int): Void {
		// ω-natural-trailwidth / ω-ternary-cuddle-tail: what rides the SAME rendered
		// line after this probe's own doc — the statement terminator, the call closer,
		// whatever the enclosing construct still owes — which the probe's own walk
		// cannot reach. Only the two rest-aware ctors charge it, and which CONSUMER
		// emitted the probe is the whole distinction (the `return` body does and the
		// assignment RHS does not; the cuddle's two else probes do and its then-branch
		// gate does not), so it travels in the node. Read ONCE here rather than inside
		// each arm: both ctors answer it the same way, and the walk is skipped for
		// every other member of the family. Taken before the `forceFlat` test rather
		// than inside each arm's `else`, where a force-flat frame discards it: the walk
		// is bounded by the pending stack and runs only for the two rest-aware ctors,
		// and hoisting the branch out is what keeps this function under the complexity
		// threshold it now sits one step below.
		final trailWidth: Int = switch f.doc {
			case IfNaturalFirstLineExceedsWithRest(_, _, _), IfArrowContinuationFitsWithRest(_, _, _, _, _):
				flatTokenWidthOfRestStack(stack);
			case _: 0;
		};
		switch (f.doc) {
			case IfNaturalFirstLineExceeds(n, breakDoc, flatDoc), IfNaturalFirstLineExceedsWithRest(n, breakDoc, flatDoc):
				// Natural-shape first-line probe: render `flatDoc`
				// speculatively at the current pen, resolving each inner
				// Group/BodyGroup/GroupWithRestProbe by its OWN `fitsFlat`
				// decision, and measure the first physical line. Crosses
				// iff that line reaches `n`. Unlike `IfFirstLineExceeds`
				// (which walks flatDoc purely flat and over-measures any
				// RHS whose own call-args wrap), this picks `flatDoc` when
				// the RHS's natural first line is short (call-args wrap)
				// and `breakDoc` when the RHS stays wide (NoWrap-pinned).
				// Canonical consumer: assignment break-after-`=`.
				//
				// Mode propagation matches the other If*Exceeds: brk-side
				// forces MBreak so a break shape carrying hardlines + Nest
				// renders correctly under an enclosing MFlat context;
				// flat-side preserves f.mode.
				//
				// `naturalFirstLineWidth` already folds `col` into its
				// accumulator (per-Group `fitsFlat(width - col, ...)` needs
				// the live running column), so the compare RHS is bare `n`
				// — NOT `col + n`, unlike the flat siblings whose measurers
				// return a from-zero width.
				if (f.forceFlat) {
					stack.push(new Frame(f.indent, f.mode, flatDoc, true, f.hardFlat));
				} else {
					final naturalCrosses: Bool = naturalFirstLineWidth(flatDoc, col, f.indent, width, true, trailWidth) >= n;
					final pushMode: Mode = naturalCrosses ? MBreak : f.mode;
					stack.push(new Frame(f.indent, pushMode, naturalCrosses ? breakDoc : flatDoc));
				}
			case IfNaturalFirstLineFitsOpenDelim(n, breakDoc, flatDoc):
				// ω-cond-paren-glued (increment-4 a1): render `flatDoc` (the
				// GLUED `(cond)` shape) iff its NATURAL first line both fits
				// within `n` AND ends at an open delimiter (`(`/`[`/`{` or an
				// arrow `->`) — i.e. the inner construct (call / array / arrow
				// lambda) LEADING-broke right after that delimiter so the cond
				// prefix stays on the open line
				// (`if (!list.exists(\n\t…\n))`). Otherwise render `breakDoc`
				// (open the cond paren). The end-on-open-delim test separates
				// a leading-broken inner call (keep glued) from one that
				// fillLine-PACKS its first arg onto the open line, or a bare
				// chain whose own operator breaks (open the paren). Mirrors
				// `IfNaturalFirstLineExceeds`'s mode propagation.
				if (f.forceFlat) {
					stack.push(new Frame(f.indent, f.mode, flatDoc, true, f.hardFlat));
				} else {
					final fits: Bool = naturalFirstLineWidth(flatDoc, col, f.indent, width) < n;
					final gluable: Bool = naturalFirstLineGluable(flatDoc, col, f.indent, width);
					final glue: Bool = fits && gluable;
					final pushMode: Mode = glue ? f.mode : MBreak;
					stack.push(new Frame(f.indent, pushMode, glue ? flatDoc : breakDoc));
				}
			case IfArrowContinuationFits(extraIndent, flatWidth, n, breakDoc, flatDoc),
				IfArrowContinuationFitsWithRest(extraIndent, flatWidth, n, breakDoc, flatDoc):
				// ω-inc5-cont: render `flatDoc` (OPEN-paren shape, arrow on its
				// own continuation line) iff the arrow's flat `(params) -> body`
				// fits at the CONTINUATION indent `f.indent + extraIndent` — NOT
				// the current pen column. The decision is committed here (at the
				// open-paren column) but the relevant width is the body's own
				// continuation line, so the probe re-bases the measure to a fresh
				// line at `f.indent + extraIndent`. `flatWidth` is the arrow
				// item's flat token width, precomputed at lowering (column-
				// independent), so the arm needs no render-time measurer. Mirrors
				// fork `preferLambdaSignatureInlineOverWrap`: keep the signature
				// inline on the continuation when it fits, else pull it up onto
				// the open-paren line and break the body.
				if (f.forceFlat) {
					stack.push(new Frame(f.indent, f.mode, flatDoc, true, f.hardFlat));
				} else {
					// ω-ternary-cuddle-tail: `trailWidth` is the tail the cuddle's else
					// probes owe — the statement terminator / call closer a ternary's last
					// line always carries and a column-independent token width cannot see.
					// Zero for the plain ctor, which the arrow head-glue and the cuddle's
					// own then-branch gate both use: the line those ask about ends at the
					// branch.
					final contFits: Bool = f.indent + extraIndent + flatWidth + trailWidth < n;
					final pushMode: Mode = contFits ? f.mode : MBreak;
					stack.push(new Frame(f.indent, pushMode, contFits ? flatDoc : breakDoc));
				}
			case IfGluedFirstLineExceeds(n, bodyIndent, breakDoc, flatDoc):
				// ω-glue-width: the body-glue width answer, three conjuncts deep.
				// Each one refuses a shape the previous two would have moved, and
				// each was measured on the two corpora before it went in.
				//
				// 1. Does the glued shape overflow? Same measurer as
				//    `IfNaturalFirstLineExceeds` — `naturalFirstLineWidth` folds
				//    `col` into its result, so the raw value is compared against `n`
				//    — but `<= n` FITS (the `Group` convention) where that sibling
				//    uses a strict `<`: this probe is calibrated to a whole rendered
				//    LINE against `maxLineLength`, and a line landing exactly on the
				//    limit is a line that fits.
				// 2/3. Is the move WORTH it? `brokenBodyIsWorthMoving` asks both
				//    remaining questions off one re-measure at the indent the break
				//    lands on, and it is called only when gate 1 fires — `&&` guards
				//    the second walk, not just its comparisons.
				//
				// `resolveOpenDelim` is left at its default `false`, where the
				// `IfNaturalFirstLineExceeds` sibling passes `true`. That flag makes
				// the walk resolve `IfNaturalFirstLineFitsOpenDelim` by its real
				// glue-vs-open predicate; turning it on here changes which shape one
				// probe family predicts, and no corpus site asked for it. Revisit it
				// with a measurement, not by matching the sibling.
				if (f.forceFlat) {
					stack.push(new Frame(f.indent, f.mode, flatDoc, true, f.hardFlat));
				} else {
					final exceeds: Bool = naturalFirstLineWidth(flatDoc, col, f.indent, width) > n
						&& brokenBodyIsWorthMoving(flatDoc, f.indent + bodyIndent, n, width);
					stack.push(new Frame(f.indent, exceeds ? MBreak : f.mode, exceeds ? breakDoc : flatDoc));
				}
			case IfTrailingCommentOverflows(n, trailWidth, code, breakDoc, flatDoc):
				pushTrailingCommentChoice(f, stack, col, width, n, trailWidth, code, breakDoc, flatDoc);
			case IfIndentWidthExceeds(flatWidth, n, breakDoc, flatDoc):
				// ω-case-sibling-symmetry: `flatWidth` is a build-time constant the
				// emitter supplies (the widest sibling's flat width), NOT a
				// measurement of `flatDoc` — that is what makes a set of siblings
				// rendered at the same indent reach ONE verdict without the
				// renderer seeing the set. Reads `f.indent`, never the live pen
				// column, so the answer is identical for every sibling and cannot
				// depend on the source's line shape. `<= n` fits, matching the
				// `Group` family (and unlike `IfArrowContinuationFits`'s strict
				// `<`, which is calibrated to a continuation line).
				if (f.forceFlat) {
					stack.push(new Frame(f.indent, f.mode, flatDoc, true, f.hardFlat));
				} else {
					final exceeds: Bool = f.indent + flatWidth > n;
					stack.push(new Frame(f.indent, exceeds ? MBreak : f.mode, exceeds ? breakDoc : flatDoc));
				}
			case _:
				// Unreachable, and the one of these tails most likely to be TESTED:
				// this helper owns every PROBE FAMILY ctor the `docs/architecture.md` table
				// documents, so a new member lands here first. `pushExceedsBranch`
				// hands seven ctors here through ONE arm and the five arms above cover
				// all of them. Falling through would push no frame and silently delete
				// the node's subtree from the output — same contract as its
				// `pushFlatWidthBranch` sibling.
				throw 'pushNaturalBranch: unrouted probe ctor ${f.doc.getName()}';
		}
	}

	/**
	 * The `IfTrailingCommentOverflows` render arm (FU12 `comments.trailingCommentOverflow: "above"`): the comment
	 * moves onto its own line above the element only when the element's natural render, alone, is ONE line that
	 * fits and the comment is what carries it past `n`. `<= n` fits, as for the glue probe: both are calibrated to a
	 * whole rendered line against `maxLineLength`. A force-flat region renders the pre-knob emit.
	 */
	private static function pushTrailingCommentChoice(
		f: Frame, stack: Array<Frame>, col: Int, width: Int, n: Int, trailWidth: Int, code: Doc, breakDoc: Doc, flatDoc: Doc
	): Void {
		if (f.forceFlat) {
			stack.push(new Frame(f.indent, f.mode, flatDoc, true, f.hardFlat));
			return;
		}
		final end: Int = naturalSingleLineEnd(code, col, f.indent, width);
		final above: Bool = end >= 0 && end <= n && end + trailWidth > n;
		stack.push(new Frame(f.indent, above ? MBreak : f.mode, above ? breakDoc : flatDoc));
	}

	/**
	 * Widths of the FIRST and the LAST physical line of `d`'s flat projection
	 * WHEN that projection carries an embedded `\n` inside a `Text` leaf — a
	 * VERBATIM multi-line token such as a raw multi-line string literal or a
	 * `#if … #end` token-splice raw (`HxCondSpliceRaw`), whose bytes (source
	 * newlines included) are emitted through a single `Text`.
	 *
	 * `first` is the width up to (not including) the first embedded newline —
	 * what the token contributes to the line it starts on. `last` is the width
	 * accumulated after the token's final embedded newline: the token's own
	 * closing line plus everything the flat projection still emits after it,
	 * which rides that same physical line.
	 *
	 * `first` is `-1` when no embedded-`Text` newline is reached before a real
	 * hardline (`Line('\n')` / `OptHardline`) or the end of the walk. `last` is
	 * `-1` when a real hardline follows the embedded one — the tail is then laid
	 * out by that break rather than by the token, so this walk does not claim to
	 * know it and a caller reading `last` falls back to its standard probe.
	 *
	 * `condSpliceFirstLine` is the third measurement and answers the SAME
	 * question as `first` — how wide is the first physical line — for a doc
	 * whose break is a real hardline instead of a `Text`-embedded newline, and
	 * ONLY when a `#if` directive was emitted before that break. That gate is
	 * what keeps it a statement about conditional-compilation splice operands:
	 * `HxCondSpliceOpExpr` models a region `HxCondSpliceRaw` used to swallow
	 * verbatim, so the same operand now reaches a `Fill` with a hardline where
	 * it used to carry embedded bytes, and the packing probe has to recognise
	 * it as the same shape. `-1` when no such break was reached. `fitsFlat`
	 * does NOT read it: committing a hardline-bearing doc to flat would emit
	 * those hardlines unindented, which is exactly why `first`/`last` refuse.
	 *
	 * Interior lines are deliberately NOT measured: they are emitted byte for
	 * byte whatever the enclosing layout decides, so no wrap can shorten them.
	 *
	 * Constructor classification (what contributes width, what defers, what
	 * stops the walk) must stay in LOCKSTEP with `fitsFlatStep`: `fitsFlat`
	 * picks between the two per doc, so a divergence would answer the same
	 * question two ways.
	 *
	 * The NATURAL walk states the same rule for itself, in one arm rather than
	 * one function: `naturalWidthStep`'s `Text` arm stops its first-line
	 * accumulation at the embedded newline. It cannot delegate here — this walk
	 * resolves every `Group` flat while the natural one resolves each by its own
	 * `fitsFlat`, so the two disagree on where the first line ends whenever a
	 * Group breaks before the token. It needs no `last` either: an
	 * `IfNaturalFirstLineExceeds` measures only its own `flatDoc`, with no
	 * rest-stack lookahead, so nothing it can place rides the token's closing
	 * line.
	 *
	 * Consumers: `fitsFlat` (both halves — a `Group` around such a token stays
	 * flat when the line it opens and the line it closes both fit) and
	 * `embeddedFirstLineWidth` (the `Fill` packing probe, `first` alone).
	 */
	private static function embeddedLineWidths(d: Doc): EmbeddedLineWidths {
		final stack: Array<Doc> = [d];
		var total: Int = 0;
		var first: Int = -1;
		var condSpliceFirstLine: Int = -1;
		var sawCondDirective: Bool = false;
		while (stack.length > 0) {
			final node: Null<Doc> = stack.pop();
			if (node == null) break;
			switch (node) {
				case Text(s):
					if (!sawCondDirective && s.ltrim().startsWith('#if')) sawCondDirective = true;
					final nl: Int = s.indexOf('\n');
					if (nl < 0) {
						total += s.length;
					} else {
						if (first < 0) first = total + nl;
						if (condSpliceFirstLine < 0 && sawCondDirective) condSpliceFirstLine = total + nl;
						// Restart the running width at the token's LAST verbatim
						// line: what follows rides that line, not a fresh indent.
						total = s.length - (s.lastIndexOf('\n') + 1);
					}
				case OptSpace(s):
					total += s.length;
				case OptSpaceSkipAfterHardline:
					total += 1;
				case Line(flat):
					if (D.isHardline(flat)) {
						if (condSpliceFirstLine < 0 && sawCondDirective) condSpliceFirstLine = total;
						return { first: first, last: -1, condSpliceFirstLine: condSpliceFirstLine };
					}
					total += flat.length;
				case OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline:
					if (condSpliceFirstLine < 0 && sawCondDirective) condSpliceFirstLine = total;
					return { first: first, last: -1, condSpliceFirstLine: condSpliceFirstLine };
				case Empty, BodyGroup(_):
					// Empty adds nothing; BodyGroup defers its own layout decision.
				case Concat(items):
					var i: Int = items.length;
					while (--i >= 0) stack.push(items[i]);
				case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _):
					DocMeasure.pushFillReversed(stack, items, sep);
				case Nest(_, inner), BreakCommit(_, inner), LeadingBreak(_, inner), Group(inner), GroupWithRestProbe(inner),
					IfBreak(_, inner), IfWidthExceeds(_, _, inner), IfFirstLineExceeds(_, _, inner), IfLineExceeds(_, _, inner),
					IfResidualLineExceeds(_, _, inner), IfFullLineExceeds(_, _, inner), IfNaturalFirstLineExceeds(_, _, inner),
					IfNaturalFirstLineExceedsWithRest(_, _, inner), IfNaturalFirstLineFitsOpenDelim(_, _, inner),
					IfArrowContinuationFits(_, _, _, _, inner), IfArrowContinuationFitsWithRest(_, _, _, _, inner),
					IfIndentWidthExceeds(_, _, _, inner), IfGluedFirstLineExceeds(_, _, _, inner),
					IfTrailingCommentOverflows(_, _, _, _, inner), Flatten(inner), WrapBoundary(inner), HardFlatten(inner),
					CollapseProbe(inner), CollapseAddProbe(inner), CollapseBoolProbe(inner), CollapseChainProbe(inner),
					ConditionalMarkerZero(inner), ConditionalMarkerDecrease(inner), BreakMark(inner, _):
					stack.push(inner);
			}
		}
		return { first: first, last: total, condSpliceFirstLine: condSpliceFirstLine };
	}

	/**
	 * One step of the rest walk an `IfFullLineExceeds` probe runs for itself
	 * (`sibling`): the line the asker shares when it keeps its content glued ends
	 * where a LATER construct on it breaks by itself, so each render-time decision
	 * met on the way is resolved the way render will resolve it once it gets there.
	 * Returns null for a node no rule covers; the plain `restNodeWidth` step then
	 * measures it flat, as every other rest walk does.
	 *
	 *  - A later full-line probe opens exactly when its own line crosses its
	 *    threshold, so the asker's line ends at that probe's break-side first line
	 *    (the `(` of a paren that opens). Every threshold is the limit or one past
	 *    it, so a line such a probe leaves unbroken is never wider than the limit.
	 *    Not a collapse-candidate paren: its open also consults its operator class
	 *    and trailing content, and it may stay glued past the limit.
	 *  - A group, or a width probe, whose own content does not fit from where it
	 *    starts breaks whatever follows it, so its content is walked broken and the
	 *    walk ends at its first line break: the open delimiter of an argument list
	 *    that breaks after `(`. That verdict depends on the column, so it is taken
	 *    only while the column is exact (`renderCol` is -1 otherwise; `penCol`
	 *    still counts a held-back `OptSpace`, which the rest-aware group charges
	 *    and the plain group and the width probes do not). A group that fits alone
	 *    may still break on what trails it, and is measured flat.
	 *  - For an asker whose break is a lone line break (`lineEnd`), a later probe of
	 *    that shape breaks when the whole flat line reaches its threshold, and a fill
	 *    on a line past the width wraps after an item, so the line ends at either.
	 *  - For the second ask of a group that yields to its rest (`flatAsker`) the
	 *    columns are the flat layout's own, so a fill that does not fit from its
	 *    column wraps on this very line, which ends after the fill's first item.
	 *    Likewise a lambda's arrow-body probe whose body does not fit from its
	 *    column breaks after the arrow whatever trails it, so the line ends there.
	 *  - A `Flatten` / `HardFlatten` region renders flat whatever it holds, so
	 *    nothing in it is a break point: it is measured without these rules.
	 */
	private static function siblingRestStep(
		node: { doc: Doc, mode: Mode }, inner: Array<{ doc: Doc, mode: Mode }>, sibling: RestSibling, renderCol: Int, penCol: Int,
		onPath: Bool
	): Null<{ add: Int, aborted: Bool }> {
		inline function broken(d: Doc): { add: Int, aborted: Bool } {
			inner.push({ doc: d, mode: MBreak });
			return { add: 0, aborted: false };
		}
		return switch node.doc {
			// A glued asker's line ends with the declaration's head: what follows may break at the glued column as it would
			// on any line too short for it, so it is not the asker's to fit.
			case Text(s, _, HeadEnd) if (sibling.glue != null): { add: s.length, aborted: true };
			case Group(innerDoc) if (renderCol >= 0): fitsFlat(sibling.width - renderCol, 0, innerDoc) ? null : broken(innerDoc);
			case GroupWithRestProbe(_), Fill(_, _, _), FillWithRestProbe(_, _, _), FillBreakAfterWrap(_, _, _),
				IfNaturalFirstLineExceeds(_, _, _) if (sibling.glue != null && renderCol >= 0):
				ungluedRestStep(node.doc, inner, sibling, renderCol, penCol);
			case GroupWithRestProbe(innerDoc) if (renderCol >= 0): fitsFlat(sibling.width - penCol, 0, innerDoc) ? null : broken(innerDoc);
			case Fill(_, _, _), FillWithRestProbe(_, _, _), FillBreakAfterWrap(_, _, _),
				IfResidualLineExceeds(_, _, _) if (sibling.flatAsker == true && renderCol >= 0):
				flatAskerRestStep(node.doc, inner, sibling, renderCol, penCol);
			case IfWidthExceeds(n, breakDoc, flatDoc) if (renderCol >= 0):
				renderCol + DocMeasure.flatTokenWidth(flatDoc) >= n ? broken(breakDoc) : null;
			case IfFirstLineExceeds(n, breakDoc, flatDoc) if (renderCol >= 0):
				renderCol + flatTokenWidthFirstLine(flatDoc) >= n ? broken(breakDoc) : null;
			case IfLineExceeds(n, breakDoc, _) if (sibling.lineEnd != null && renderCol >= 0 && breaksLineAlone(breakDoc)):
				sibling.lineEnd >= n ? { add: 0, aborted: true } : null;

			case IfFullLineExceeds(_, breakDoc, _) if (onPath && (!sibling.groupAsker || sibling.flatAsker == true)):
				final open: { width: Int, broke: Bool } = flatTokenWidthFirstLineWithBreak(breakDoc, false);
				open.broke && findCollapseProbe(breakDoc) == null ? { add: open.width, aborted: true } : null;

			case Flatten(innerDoc), HardFlatten(innerDoc):
				final region: Array<{ doc: Doc, mode: Mode }> = [{ doc: innerDoc, mode: node.mode }];
				var add: Int = 0;
				var aborted: Bool = false;
				while (region.length > 0 && !aborted) {
					final top: Null<{ doc: Doc, mode: Mode }> = region.pop();
					if (top == null) break;
					final step: { add: Int, aborted: Bool } = restNodeWidth(top, region, false);
					add += step.add;
					aborted = step.aborted;
				}
				{ add: add, aborted: aborted };
			case _: null;
		};
	}

	/**
	 * The `siblingRestStep` of a node under the second ask of a group that yields to its rest (`RestSibling.flatAsker`),
	 * whose columns are the flat layout's own: a construct that does not fit from its column breaks on this very line,
	 * whatever trails it, and ends it there. `null` measures the node flat.
	 */
	private static function flatAskerRestStep(
		doc: Doc, inner: Array<{ doc: Doc, mode: Mode }>, sibling: RestSibling, renderCol: Int, penCol: Int
	): Null<{ add: Int, aborted: Bool }> {
		switch doc {
			case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _):
				// The fill wraps after its first item.
				if (items.length < 2 || fitsFlat(sibling.width - penCol, 0, doc)) return null;
				return { add: DocMeasure.flatTokenWidth(items[0]) + DocMeasure.flatTokenWidth(sep), aborted: true };
			case IfResidualLineExceeds(n, breakDoc, flatDoc):
				// A lambda's arrow-body probe breaks after the arrow when its body alone reaches the threshold from its
				// column. A brace body or one that opens its own construct is not told apart: the call's own paren probe
				// ends the line before it, or both readings keep the line within the limit.
				if (renderCol + DocMeasure.flatTokenWidth(flatDoc) < n) return null;
				inner.push({ doc: breakDoc, mode: MBreak });
				return { add: 0, aborted: false };
			case _:
				return null;
		}
	}

	/**
	 * The `siblingRestStep` of a probe under a glued asker (`RestSibling.glue`), whose columns are the unglued line's:
	 * each break of the declaration's head decides the layout the head takes without the glue, so only a break it takes
	 * anyway ends the asker's line. `null` measures the node flat.
	 */
	private static function ungluedRestStep(
		doc: Doc, inner: Array<{ doc: Doc, mode: Mode }>, sibling: RestSibling, renderCol: Int, penCol: Int
	): Null<{ add: Int, aborted: Bool }> {
		final lineEnd: Int = sibling.lineEnd ?? 0;
		final lineFits: Bool = lineEnd <= sibling.width;
		switch doc {
			case GroupWithRestProbe(d):
				// A group that fits by itself still breaks when its line does not fit; whether its own rest forces that
				// is beyond this walk, so such a group keeps the decision at the glued column.
				final glue: Int = sibling.glue ?? 0;
				if (fitsFlat(sibling.width - penCol, 0, d) && (lineFits || fitsFlat(sibling.width - penCol - glue, 0, d))) return null;
				inner.push({ doc: d, mode: MBreak });
				return { add: 0, aborted: false };
			case Fill(items, sep, reserve), FillWithRestProbe(items, sep, reserve), FillBreakAfterWrap(items, sep, reserve):
				// The items the fill packs on its first line, each decided as the render decides it, up to its break;
				// the line's content after the fill is what the unglued line holds past the fill laid flat. An item that
				// fits unglued but not at the glued column packs the glued line differently, so the asker's line crosses.
				if (lineFits || items.length < 2) return null;
				final restAfter: Int = Std.int(Math.max(0, lineEnd - renderCol - DocMeasure.flatTokenWidth(doc)));
				final leadingBreak: Int = doc.match(FillBreakAfterWrap(_, _, _)) ? 0 : -1;
				final glue: Int = sibling.glue ?? 0;
				var col: Int = renderCol + DocMeasure.flatTokenWidth(items[0]);
				for (k in 1...items.length) {
					final probe: Frame = Frame.fillCont(
						sibling.col, items, k, sep, reserve ?? 0, false, doc.match(FillWithRestProbe(_, _, _)), false, leadingBreak
					);
					if (!fillItemFits(probe, col, sibling.width, restAfter, false))
						return { add: col - renderCol + sepWidthBeforeBreak(sep), aborted: true };
					if (!fillItemFits(probe, col + glue, sibling.width, restAfter, false)) return { add: sibling.width, aborted: true };
					col += DocMeasure.flatTokenWidth(Concat([sep, items[k]]));
				}
				return null;
			case IfNaturalFirstLineExceeds(n, _, flatDoc):
				// A relocating break the unglued line does not take leaves its content on the asker's line.
				if (naturalFirstLineWidth(flatDoc, renderCol, sibling.col, sibling.width, true) >= n) return { add: 0, aborted: true };
				inner.push({ doc: flatDoc, mode: MFlat });
				return { add: 0, aborted: false };
			case _:
				return null;
		}
	}

	/**
	 * Whether `d`, pushed on its own as the glued side of a probe, renders exactly
	 * as `DocMeasure.flatTokenWidth` measures it whenever its line fits: on one
	 * line and at that width, so the column every later construct is reached at is
	 * the measured one. Positive list: text, soft breaks and `IfBreak`s inside a
	 * group (a group whose content fits stays flat), force-flat regions and the
	 * render-transparent markers. Everything else answers false: a hardline or a
	 * verbatim multi-line token, a deferred body (not counted in the width), a soft
	 * break outside a group (it follows the enclosing frame's mode), and every
	 * probe that reads the rest of the line or its own threshold, which may break against a rest the asker no longer
	 * counts. With `restProbeEnds` (a `GroupWithRestProbe` asker, `RestSibling.groupAsker`) a rest-aware group counts
	 * as measured too: it renders flat as measured, or it breaks and ends the line before any column after it matters.
	 * With `measuredEnd` (the column `d` ends at when it renders as measured, `-1` unknown) a `lineLength` threshold
	 * probe whose threshold lies past it counts too: everything before it rendered as measured, so its own flat width
	 * ends at or before `measuredEnd` and it takes its flat side.
	 */
	private static function rendersAsMeasured(d: Doc, restProbeEnds: Bool = false, measuredEnd: Int = -1): Bool {
		final stack: Array<RouteEntry> = [{
			doc: d,
			grouped: false,
			forceFlat: false,
			hardFlat: false
		}];
		while (stack.length > 0) {
			final e: Null<RouteEntry> = stack.pop();
			if (e == null) break;
			switch e.doc {
				case Empty, OptSpace(_), OptSpaceSkipAfterHardline:
				case Text(s):
					if (s.indexOf('\n') >= 0) return false;
				case Line(flat):
					if (!e.grouped || D.isHardline(flat)) return false;
				case GroupWithRestProbe(_) if (!e.forceFlat && !restProbeEnds):
					// Its fit also weighs the tail after it, so fitting content may still
					// break. A force-flat region renders it flat without asking.
					return false;
				case LeadingBreak(_, _) if (!e.forceFlat):
					// Its break is rendered everywhere but in a force-flat region.
					return false;
				case IfBreak(_, _) if (!e.grouped):
					return false;
				case IfWidthExceeds(n, _, fl) if (measuredEnd >= 0 && n > measuredEnd):
					stack.push({
						doc: fl,
						grouped: e.grouped,
						forceFlat: e.forceFlat,
						hardFlat: e.hardFlat
					});
				case _ if (pushRouteChildren(e, stack)):
				case _:
					return false;
			}
		}
		return true;
	}

	/**
	 * Whether a rest node the sibling-aware walk just stepped over leaves the
	 * running column exact. A node a sibling rule resolved (`predicted`) was
	 * measured the way render lays it out, except a force-flat region, which is
	 * exact only when its content is. Of the rest, only the leaves and transparent
	 * wrappers, and the column-deciding nodes that were evaluated at an exact
	 * column and came out flat (a group or width probe answering null), stay exact;
	 * anything measured on a guessed flat side does not, except, under
	 * `restProbeEnds`, a rest-aware group, for the reason `rendersAsMeasured` gives.
	 */
	private static function keepsColumnExact(d: Doc, predicted: Bool, restProbeEnds: Bool = false): Bool {
		return switch d {
			case Flatten(_), HardFlatten(_): rendersAsMeasured(d, restProbeEnds);
			case _ if (predicted): true;
			case GroupWithRestProbe(_) if (restProbeEnds): true;
			case Empty, OptSpace(_), OptSpaceSkipAfterHardline, Line(_), Concat(_), Nest(_, _), WrapBoundary(_), BreakCommit(_, _),
				CollapseProbe(_), CollapseAddProbe(_), CollapseBoolProbe(_), CollapseChainProbe(_), ConditionalMarkerZero(_),
				ConditionalMarkerDecrease(_), BreakMark(_, _), IfBreak(_, _), Group(_), IfWidthExceeds(_, _, _),
				IfFirstLineExceeds(_, _, _):
				true;
			case Text(s): s.indexOf('\n') < 0;
			case _: false;
		};
	}

	/**
	 * Whether a probe's break branch starts with a lone open delimiter and a forced
	 * break: the paren-open shape, which moves the probe's whole content off its
	 * line. Only such a probe trusts the column-dependent breaks of what follows it
	 * (`RestSibling.exactCol`): its layout question is whether its OWN span crosses,
	 * and when a later argument list is what crosses, that list is the break. A chain
	 * probe keeps its head on the line and breaks between links, and there its own
	 * link is the better break than a short argument list its flat width pushed past
	 * the limit.
	 */
	private static function opensDelimiterAlone(breakDoc: Doc): Bool {
		final open: { width: Int, broke: Bool } = flatTokenWidthFirstLineWithBreak(breakDoc, false);
		return open.broke && open.width == 1 && DocMeasure.firstVisibleTextStartsWith(breakDoc, '('.code);
	}

	/**
	 * Whether a probe's break branch is a lone line break: the metadata-run shape, whose break moves everything after it
	 * to the next line, so the column of its glued side is exact and its line ends where a later such break fires.
	 */
	private static function breaksLineAlone(breakDoc: Doc): Bool {
		final open: { width: Int, broke: Bool } = flatTokenWidthFirstLineWithBreak(breakDoc, false);
		return open.broke && open.width == 0 && DocMeasure.flatTokenWidth(breakDoc) == 0;
	}

	/**
	 * Whether a one-sided node the plain rest step walks keeps the walk on the path
	 * render takes, whatever the column. Leaves and wrappers do; so do a group and a
	 * fill, whose content render emits in either mode (a break only ends the line
	 * sooner), and an `IfBreak`, whose mode is real while the path holds: a group the
	 * walk could not decide had its break route measured by `unresolvedAlternative`.
	 * A two-sided node is `unresolvedAlternative`'s; anything else ends the path.
	 */
	private static function keepsRenderedPath(d: Doc): Bool {
		return switch d {
			case Empty, Text(_), OptSpace(_), OptSpaceSkipAfterHardline, Line(_), Concat(_), Nest(_, _), WrapBoundary(_), CollapseProbe(_),
				CollapseAddProbe(_), CollapseBoolProbe(_), CollapseChainProbe(_), ConditionalMarkerZero(_), ConditionalMarkerDecrease(_),
				BreakMark(_, _), Flatten(_), HardFlatten(_), Group(_), GroupWithRestProbe(_), Fill(_, _, _), FillWithRestProbe(_, _, _),
				FillBreakAfterWrap(_, _, _), LeadingBreak(_, _), BreakCommit(_, _), IfBreak(_, _), IfWidthExceeds(_, _, _),
				IfFirstLineExceeds(_, _, _):
				true;
			case _: false;
		};
	}

	/**
	 * The route the plain rest step does NOT walk through `node`, when render may
	 * take it: the break side of every probe the sibling walk leaves unresolved (a
	 * width probe only while the column is inexact, since at an exact column its null
	 * answer was a verdict), and the broken content of a group whose mode the walk
	 * guessed (a plain group off an exact column, a rest-aware group whose fit also
	 * weighs its tail). Null for a node render lays out one way.
	 */
	private static function unresolvedAlternative(node: { doc: Doc, mode: Mode }, exact: Bool): Null<Doc> {
		return switch node.doc {
			case Group(inner): exact ? null : inner;
			case GroupWithRestProbe(inner): inner;
			case IfWidthExceeds(_, brk, _), IfFirstLineExceeds(_, brk, _): exact ? null : brk;
			case IfLineExceeds(_, brk, _), IfResidualLineExceeds(_, brk, _), IfFullLineExceeds(_, brk, _),
				IfNaturalFirstLineExceeds(_, brk, _), IfNaturalFirstLineExceedsWithRest(_, brk, _),
				IfNaturalFirstLineFitsOpenDelim(_, brk, _), IfArrowContinuationFits(_, _, _, brk, _),
				IfArrowContinuationFitsWithRest(_, _, _, brk, _), IfIndentWidthExceeds(_, _, brk, _), IfGluedFirstLineExceeds(_, _, brk, _),
				IfTrailingCommentOverflows(_, _, _, brk, _):
				brk;
			case _: null;
		};
	}

	/**
	 * The routes `d` can take on the current line when it renders broken (outside
	 * any force-flat region), summarised as the widest line one ends on (`ends`,
	 * at its first break) and the widest width one runs on with past `d` (`cont`),
	 * negative for none; null when some route is not known. A group's content counts
	 * as flat, which a group that breaks only shortens; a nested full-line probe ends
	 * its route at its open delimiter or fits the limit; every other two-sided node
	 * splits the route into both of its sides, to `MAX_ROUTE_DEPTH`. A verbatim
	 * multi-line token, a deferred body or any other node answers null. Positive
	 * list.
	 */
	private static function alternativeLineWidth(
		d: Doc, grouped: Bool = false, forceFlat: Bool = false, hardFlat: Bool = false, depth: Int = 0
	): Null<RouteWidths> {
		if (depth > MAX_ROUTE_DEPTH) return null;
		final stack: Array<RouteEntry> = [{
			doc: d,
			grouped: grouped,
			forceFlat: forceFlat,
			hardFlat: hardFlat
		}];
		var width: Int = 0;
		var ends: Int = -1;
		inline function broke(at: Int): RouteWidths {
			return { ends: at > ends ? at : ends, cont: -1 };
		}
		while (stack.length > 0) {
			final e: Null<RouteEntry> = stack.pop();
			if (e == null) break;
			switch e.doc {
				case Empty:
				case Text(s):
					if (s.indexOf('\n') >= 0) return null;
					width += s.length;
				case OptSpace(s):
					width += s.length;
				case OptSpaceSkipAfterHardline:
					width += 1;
				case Line(flat):
					if (D.isHardline(flat) || !e.grouped) return broke(width);
					width += flat.length;
				case OptHardline, OptHardlineSkipAtOpenDelim, OptHardlineSkipBeforeHardline:
					return broke(width);
				case LeadingBreak(_, _) if (!e.forceFlat):
					return broke(width);
				case IfFullLineExceeds(_, brk, _) if (!e.forceFlat && findCollapseProbe(brk) == null):
					// A nested full-line probe either opens, ending this route's line at its
					// open delimiter, or stays glued because its line fits the limit, when the
					// route needs no bound at all.
					final open: { width: Int, broke: Bool } = flatTokenWidthFirstLineWithBreak(brk, false);
					return open.broke ? broke(width + open.width) : null;
				case _ if (pushRouteChildren(e, stack)):
				case _:
					// Any other two-sided node splits the route: both of its sides are walked,
					// the widest line either ends on is kept, and the widest side that runs on
					// is the width the route continues with. A force-flat region renders the
					// flat side only.
					final split: Null<RouteWidths> = splitRoute(e, depth);
					if (split == null) return null;
					if (split.ends >= 0 && width + split.ends > ends) ends = width + split.ends;
					if (split.cont < 0) return { ends: ends, cont: -1 };
					width += split.cont;
			}
		}
		return { ends: ends, cont: width };
	}

	/**
	 * The break and flat sides of every two-sided `Doc` node the route walk splits
	 * on, or null for any other node.
	 */
	private static function twoSides(d: Doc): Null<{ brk: Doc, fl: Doc }> {
		return switch d {
			case IfWidthExceeds(_, brk, fl), IfFirstLineExceeds(_, brk, fl), IfLineExceeds(_, brk, fl), IfResidualLineExceeds(_, brk, fl),
				IfFullLineExceeds(_, brk, fl), IfNaturalFirstLineExceeds(_, brk, fl), IfNaturalFirstLineExceedsWithRest(_, brk, fl),
				IfNaturalFirstLineFitsOpenDelim(_, brk, fl), IfArrowContinuationFits(_, _, _, brk, fl),
				IfArrowContinuationFitsWithRest(_, _, _, brk, fl), IfIndentWidthExceeds(_, _, brk, fl),
				IfGluedFirstLineExceeds(_, _, brk, fl), IfTrailingCommentOverflows(_, _, _, brk, fl):
				{ brk: brk, fl: fl };
			case _: null;
		};
	}

	/**
	 * Records in `routes` what `node`, stepped over on the walked route, adds to the
	 * routes the walk did not take. A two-sided node render may lay out the other way
	 * (`unresolvedAlternative`) has that route bounded (`alternativeLineWidth`): the
	 * widest line one ends on raises `altLine`, the extra width of one that runs on
	 * raises `surplus`, and suspends every prediction inside the walked side of `node` (`suspendedAbove`), since what
	 * follows `node` on that route's line would go uncounted. A route that cannot be bounded, or any node outside
	 * `keepsRenderedPath`, takes the walk off the rendered path, where no later paren
	 * ends the line.
	 */
	private static function recordRoute(routes: RestRoutes, node: { doc: Doc, mode: Mode }, exact: Bool, total: Int, height: Int): Void {
		if (!routes.onPath) return;
		final alt: Null<Doc> = unresolvedAlternative(node, exact);
		if (alt == null) {
			if (!keepsRenderedPath(node.doc)) routes.onPath = false;
			return;
		}
		final route: Null<RouteWidths> = alternativeLineWidth(alt);
		if (route == null) {
			routes.onPath = false;
			return;
		}
		if (route.ends >= 0 && total + routes.surplus + route.ends > routes.altLine) routes.altLine = total + routes.surplus + route.ends;
		final extra: Int = route.cont - DocMeasure.flatTokenWidth(node.doc);
		if (extra > 0) routes.surplus += extra;
		// A route that runs on past `node` carries what follows `node` on its line,
		// which a prediction made INSIDE `node`'s walked side would never measure:
		// nothing inside that subtree may end the walk.
		if (route.cont >= 0) routes.suspendedAbove.push(height);
	}

	/**
	 * Pushes the children of a render-structural node onto `stack` in the state render
	 * gives them, and answers whether `e` was one. The ONE mirror of render's child
	 * transitions that both `rendersAsMeasured` and `alternativeLineWidth` walk with:
	 * a wrapper keeps the state; a group, a force-flat region and a flat fill render
	 * their content flat; an `IfBreak` takes the side its mode picks; a `LeadingBreak`
	 * is its content; a `WrapBoundary` is survived by a hard region and ends a soft
	 * one, which restores break mode. Each walker rejects what it cannot measure
	 * before asking.
	 */
	private static function pushRouteChildren(e: RouteEntry, stack: Array<RouteEntry>): Bool {
		inline function push(x: Doc, grouped: Bool, forceFlat: Bool, hardFlat: Bool): Void {
			stack.push({
				doc: x,
				grouped: grouped,
				forceFlat: forceFlat,
				hardFlat: hardFlat
			});
		}
		switch e.doc {
			case Concat(items):
				var k: Int = items.length;
				while (--k >= 0) push(items[k], e.grouped, e.forceFlat, e.hardFlat);
			case Nest(_, x), CollapseProbe(x), CollapseAddProbe(x), CollapseBoolProbe(x), CollapseChainProbe(x), ConditionalMarkerZero(x),
				ConditionalMarkerDecrease(x), BreakMark(x, _), LeadingBreak(_, x), BreakCommit(_, x):
				push(x, e.grouped, e.forceFlat, e.hardFlat);
			case WrapBoundary(x):
				if (e.hardFlat)
					push(x, e.grouped, true, true)
				else
					push(x, e.grouped && !e.forceFlat, false, false);
			case Group(x), GroupWithRestProbe(x):
				push(x, true, e.forceFlat, e.hardFlat);
			case IfBreak(brk, fl):
				push(e.grouped ? fl : brk, e.grouped, e.forceFlat, e.hardFlat);
			case Fill(items, sep, _), FillWithRestProbe(items, sep, _), FillBreakAfterWrap(items, sep, _) if (e.grouped):
				var k: Int = items.length;
				while (k > 0) {
					k--;
					push(items[k], true, e.forceFlat, e.hardFlat);
					if (k > 0) push(sep, true, e.forceFlat, e.hardFlat);
				}
			case Flatten(x):
				push(x, true, true, e.hardFlat);
			case HardFlatten(x):
				push(x, true, true, true);
			case _:
				return false;
		}
		return true;
	}

	/**
	 * Both routes through a two-sided node an `alternativeLineWidth` walk meets:
	 * the widest line either ends on and the widest width either runs on with (a
	 * force-flat region renders the flat side only), or null when `e` is not
	 * two-sided or a side is not known.
	 */
	private static function splitRoute(e: RouteEntry, depth: Int): Null<RouteWidths> {
		final sides: Null<{ brk: Doc, fl: Doc }> = twoSides(e.doc);
		if (sides == null) return null;
		final fl: Null<RouteWidths> = alternativeLineWidth(sides.fl, e.grouped, e.forceFlat, e.hardFlat, depth + 1);
		final brk: Null<RouteWidths> = e.forceFlat
			? { ends: -1, cont: -1 }
			: alternativeLineWidth(sides.brk, false, false, false, depth + 1);
		return fl == null || brk == null
			? null
			: { ends: fl.ends > brk.ends ? fl.ends : brk.ends, cont: fl.cont > brk.cont ? fl.cont : brk.cont };
	}

	/**
	 * Whether the rest walk may predict for the node it just popped at inner-stack
	 * index `height`: it is on the rendered path and inside no run-on node's subtree.
	 * A suspension recorded above `height` belonged to a node the walk has now left,
	 * so it ends here.
	 */
	private static function predictsAt(routes: RestRoutes, height: Int): Bool {
		final suspended: Array<Int> = routes.suspendedAbove;
		while (suspended.length > 0 && height < suspended[suspended.length - 1]) suspended.pop();
		return routes.onPath && suspended.length == 0;
	}

	/**
	 * omega-fill-literal-run: a run of consecutive collection items is ONE unit of
	 * a leading-break fill. A run that fits one line joins the items before it when
	 * it fits there, else starts its own line, and ends its line either way; a run
	 * wider than a line keeps one collection per line. `1` joins, `0` breaks, `-1`
	 * leaves the item to the ordinary probe (no run, or a too-wide run's head).
	 * A run ending at the fill's last item leaves `lastReserve` cols free after it, any other run `sepHead`.
	 */
	private static function literalRunFit(f: Frame, items: Array<Doc>, col: Int, width: Int, lastReserve: Int, sepHead: Int): Int {
		final idx: Int = f.fillIdx;
		final sep: Null<Doc> = f.fillSep;
		if (sep == null) return -1;
		if (CollectionRun.startsCollection(items[idx])) {
			final s: Int = CollectionRun.collectionRunStart(items, idx);
			final e: Int = CollectionRun.collectionRunEnd(items, idx);
			if (e == s) return -1;
			final reserve: Int = e == items.length - 1 ? lastReserve : sepHead;
			final run: Doc = CollectionRun.collectionRunDoc(items, sep, s, e);
			if (!fitsFlat(width - f.indent - reserve, f.indent, run)) return idx > s ? 0 : -1;
			return idx > s || fitsFlat(width - col - reserve, f.indent, Concat([sep, run])) ? 1 : 0;
		}
		final s: Int = CollectionRun.collectionRunStart(items, idx - 1);
		final endsRun: Bool = CollectionRun.startsCollection(items[idx - 1]) && s < idx - 1;
		return endsRun && fitsFlat(width - f.indent - sepHead, f.indent, CollectionRun.collectionRunDoc(items, sep, s, idx - 1)) ? 0 : -1;
	}

}
