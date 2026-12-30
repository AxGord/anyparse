package unit.check.scan;

import anyparse.check.Check.FixEdit;
import anyparse.check.scan.CheckScan;

/** `CheckScan.nonOverlappingEdits`: which of a check's edits one splice may take together. */
class NonOverlappingEditsTest extends Test {

	/** The edit that starts first is kept whatever the order the edits come in, so an outer one outranks the one inside it. */
	@:pin('control')
	@:killer('M-SCAN-EDITS-UNSORTED')
	public function testTheOuterEditIsKeptWhateverTheOrder(): Void {
		Assert.equals('outer', kept([edit(4, 6, 'inner'), edit(0, 10, 'outer')]));
	}

	/** Two edits that only touch do not overlap. */
	@:pin('control')
	@:killer('M-SCAN-ADJACENT-EDIT-DROPPED')
	public function testAdjacentEditsAreBothKept(): Void {
		Assert.equals('left right', kept([edit(0, 4, 'left'), edit(4, 6, 'right')]));
	}

	/** The texts of the edits kept, in order. */
	private static function kept(edits: Array<FixEdit>): String {
		return CheckScan.nonOverlappingEdits(edits).map(e -> e.text).join(' ');
	}

	/** The edit replacing `[from, to)` with `text`. */
	private static function edit(from: Int, to: Int, text: String): FixEdit {
		return { span: new Span(from, to), text: text };
	}

}
