package unit.format;

import anyparse.core.D;
import anyparse.core.Doc;
import anyparse.core.Renderer;
import anyparse.format.RegionMarkerGaps;

/**
 * A region's marker-gap slots resolve to the counts of the markers beside them: the opening and `#else` leads, the
 * last trailing slot before `#end`, the others before a continuing marker; `multilineOnly` asks a multi-line branch.
 */
final class RegionMarkerGapsTest extends Test {

	public function new(): Void {
		super();
	}

	@:pin('control')
	@:killer('M-MARKER-GAP-LAST-TRAIL')
	public function testEachSlotReadsTheCountOfItsMarker(): Void {
		final doc: Doc = RegionMarkerGaps.decide(region(false), new RegionMarkerGaps(1, 2, 3, 4));
		Assert.equals('#if a\n\nx\n\n\n#else\n\n\n\ny\n\n\n\n\n#end', Renderer.render(doc, 80));
	}

	@:pin('control')
	@:killer('M-MARKER-GAP-MULTILINE-ONLY')
	public function testMultilineOnlyAsksForAMultilineBranch(): Void {
		final gaps: RegionMarkerGaps = new RegionMarkerGaps(0, 1, 1, 0, true);
		Assert.equals('#if a\nx\n#else\ny\n#end', Renderer.render(RegionMarkerGaps.decide(region(false), gaps), 80));
		Assert.equals('#if a\nx\n\n#else\n\ny\n#end', Renderer.render(RegionMarkerGaps.decide(region(true), gaps), 80));
	}

	@:pin('guard')
	public function testAnUnresolvedSlotRendersNothing(): Void {
		Assert.equals('#if a\nx\n#else\ny\n#end', Renderer.render(region(false), 80));
	}

	/** `#if a` / `x` / `#else` / `y` / `#end` with every slot its bodies put; `multiline` marks the first body. */
	private static function region(multiline: Bool): Doc {
		return D.concat([
			D.text('#if a'),
			D.hardline(),
			RegionMarkerGaps.leadSlot(false),
			D.text('x'),
			RegionMarkerGaps.trailSlot(multiline),
			D.hardline(),
			D.text('#else'),
			D.hardline(),
			RegionMarkerGaps.leadSlot(true),
			D.text('y'),
			RegionMarkerGaps.trailSlot(false),
			D.hardline(),
			D.text('#end')
		]);
	}

}
