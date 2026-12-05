package anyparse.format;

import anyparse.core.D;
import anyparse.core.Doc;
import anyparse.core.DocIdentityMap;

/**
 * The one answer to "how many blank lines separate a preprocessor region's directives from its branch bodies": an
 * exact count after the directive opening a branch (the fallback branch has its own), before a directive that
 * continues the region and before the closing one. `0` keeps a directive tight.
 *
 * A branch body carrying `@:fmt(markerGapSlots(knob))` puts a slot beside each of its pads, and the region carrying
 * `@:fmt(markerGaps(knob))` resolves them in one walk, since only the region knows which body is last and whether
 * any of its branches spans several lines. A slot is an `IfIndentWidthExceeds` in a band of widths no other vote
 * uses, so one nothing resolves renders its empty flat side: the marker stays tight.
 */
@:nullSafety(Strict) final class RegionMarkerGaps {

	private static inline final AFTER_OPEN: Int = -0x30000001;
	private static inline final AFTER_ELSE: Int = -0x30000002;
	private static inline final BEFORE_ONE_LINE: Int = -0x30000003;
	private static inline final BEFORE_MULTILINE: Int = -0x30000004;

	/** Blank lines after `#if <cond>` and after `#elseif <cond>`. */
	public final afterIf: Int;

	/** Blank lines before `#elseif` and before `#else`. */
	public final beforeElse: Int;

	/** Blank lines after `#else`. */
	public final afterElse: Int;

	/** Blank lines before `#end`. */
	public final beforeEnd: Int;

	/** Whether the counts apply only to a region one of whose branches spans several lines; a region of one-line branches stays tight. */
	public final multilineOnly: Bool;

	/** Whether any count is set, so a body puts its slots at all; with none the Doc is exactly the one without slots. */
	public final active: Bool;

	public function new(
		afterIf: Int = 0, beforeElse: Int = 0, afterElse: Int = 0, beforeEnd: Int = 0, multilineOnly: Bool = false
	) {
		this.afterIf = afterIf;
		this.beforeElse = beforeElse;
		this.afterElse = afterElse;
		this.beforeEnd = beforeEnd;
		this.multilineOnly = multilineOnly;
		active = afterIf > 0 || beforeElse > 0 || afterElse > 0 || beforeEnd > 0;
	}

	/** The slot after a branch's opening marker: `#else` when `elseBranch`, else `#if` or `#elseif`. */
	public static function leadSlot(elseBranch: Bool): Doc {
		return slotOf(elseBranch ? AFTER_ELSE : AFTER_OPEN);
	}

	/** The slot before the marker that ends a branch; `multiline` says the branch body spans several lines. */
	public static function trailSlot(multiline: Bool): Doc {
		return slotOf(multiline ? BEFORE_MULTILINE : BEFORE_ONE_LINE);
	}

	/**
	 * Every slot of `region` resolved to its blank lines: the last trailing slot stands before `#end`, every other
	 * trailing slot before a marker that continues the region. A region nested in a branch resolved its own first.
	 */
	public static function decide(region: Doc, gaps: RegionMarkerGaps): Doc {
		if (!gaps.active) return region;
		final slots: Array<Doc> = [];
		final seen: DocIdentityMap<Bool> = new DocIdentityMap();
		function collect(d: Doc): Void {
			if (seen.get(d) != null) return;
			seen.set(d, true);
			if (code(d) != 0) {
				slots.push(d);
				return;
			}
			D.mapChildrenShared(d, c -> {
				collect(c);
				c;
			});
		}
		collect(region);
		if (slots.length == 0) return region;
		var lastTrail: Int = -1;
		var multiline: Bool = false;
		for (i => slot in slots) {
			final c: Int = code(slot);
			if (c == BEFORE_ONE_LINE || c == BEFORE_MULTILINE) lastTrail = i;
			if (c == BEFORE_MULTILINE) multiline = true;
		}
		final applies: Bool = multiline || !gaps.multilineOnly;
		final memo: DocIdentityMap<Doc> = new DocIdentityMap();
		for (i => slot in slots) {
			final count: Int = switch code(slot) {
				case AFTER_OPEN: gaps.afterIf;
				case AFTER_ELSE: gaps.afterElse;
				case _: i == lastTrail ? gaps.beforeEnd : gaps.beforeElse;
			};
			memo.set(slot, applies ? blanks(count) : Doc.Empty);
		}
		function walk(n: Doc): Doc {
			final hit: Null<Doc> = memo.get(n);
			if (hit != null) return hit;
			final out: Doc = D.mapChildrenShared(n, walk);
			memo.set(n, out);
			return out;
		}
		return walk(region);
	}

	private static inline function slotOf(code: Int): Doc {
		return Doc.IfIndentWidthExceeds(code, 0, Doc.Empty, Doc.Empty);
	}

	/** The slot code of `d`, or `0` when `d` is no slot. */
	private static function code(d: Doc): Int {
		return switch d {
			case Doc.IfIndentWidthExceeds(v, _, _, _) if (v <= AFTER_OPEN && v >= BEFORE_MULTILINE): v;
			case _: 0;
		};
	}

	private static function blanks(count: Int): Doc {
		return count <= 0 ? Doc.Empty : Doc.Concat([ for (_ in 0...count) D.hardline() ]);
	}

}
