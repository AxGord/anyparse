package unit.check.common.design;

import anyparse.check.SourceEntry;
import anyparse.check.common.design.PreferFinalTypedefFields;

/**
 * `prefer-final-typedef-fields` reads the use sites too: a typedef spelled inline as a structure type of mutable fields (the same
 * field names) is kept, because the compiler refuses to unify a `final` field with a mutable one in either direction. A type that
 * only overlaps its field names is not a use of the typedef and leaves the finding.
 */
class PreferFinalTypedefFieldsUseSiteTest extends Test {

	private static final PT: SourceEntry = { file: 'src/pkg/Pt.hx', source: 'package pkg;\n\ntypedef Pt = { x:Int, y:Int }\n' };

	@:pin('control')
	@:killer('M-PFTF-SHAPES-NOT-COLLECTED')
	public function testATypedefAnInlineStructureTypeNamesIsKept(): Void {
		Assert.same([], reported([PT, use('w:{x:Int, y:Int}')]));
		Assert.same([], reported([PT, use('w:{y:Int, x:Int}')]));
		Assert.same([], reported([PT, use('w:Array<{x:Int, y:Int}>')]));
		Assert.same([], reported([PT, use('w:{var x:Int; var y:Int;}')]));
	}

	@:pin('control')
	@:killer('M-PFTF-SHAPE-SUBSET')
	@:killer('M-PFTF-SHAPE-NAMES-UNCHECKED')
	public function testAnUnrelatedOrFinalInlineTypeKeepsTheFinding(): Void {
		Assert.same(['Pt'], reported([PT, use('w:{a:Int}')]));
		Assert.same(['Pt'], reported([PT, use('w:{x:Int, a:Int}')]));
		Assert.same(['Pt'], reported([PT, use('w:{x:Int}')]));
		Assert.same(['Pt'], reported([PT, use('w:{var x:Int; var y:Int; var z:Int;}')]));
		Assert.same(['Pt'], reported([PT, use('w:{final x:Int; final y:Int;}')]));
		Assert.same(['Pt'], reported([PT, use('w:Int')]));
	}

	private function reported(files: Array<SourceEntry>): Array<String> {
		return CheckFixture.violationsIn(new PreferFinalTypedefFields(), files).map(v -> v.message.split('\'')[1]);
	}

	private static function use(params: String): SourceEntry {
		return { file: 'src/app/User.hx', source: 'package app;\n\nclass User {\n\tpublic static function f($params):Void {}\n}\n' };
	}

}
