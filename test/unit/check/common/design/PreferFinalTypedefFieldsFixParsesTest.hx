package unit.check.common.design;

import anyparse.check.Check.FixEdit;
import anyparse.check.common.design.PreferFinalTypedefFields;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CanonicalEdit;
import anyparse.runtime.Span;

/**
 * The `prefer-final-typedef-fields` fix of a short typedef whose last field has a generic, dotted or function type is a
 * text the grammar parses: the writer takes the splice through `CanonicalEdit.canonicalize` and every field comes out `final`,
 * and a refused result shows the emitted line it failed on.
 */
class PreferFinalTypedefFieldsFixParsesTest extends Test {

	private static final NEVER: String = '{"whitespace": {"typedefSemicolon": "never"}}';

	@:pin('control')
	@:killer('M-PFTF-END-LAST-CHILD')
	public function testTheFixOfAShortTypedefParsesWhateverTheLastFieldType(): Void {
		final bodies: Array<String> = [
			'typedef Params = { language:String, ageGroups:Array<String> }',
			'private typedef Wait = { release:()->Void, timer:Timer, cloudId:Int }',
			'typedef Tab = {\n\tdescriptor:Descriptor,\n\tbutton:Button,\n\tbox:Box,\n\tfooter:Null<Sprite>\n}',
			'typedef Dict = { n:Int, t:haxe.ds.Map<String, Int> }',
			'typedef Cb = { n:Int, f:(Int)->Void }'
		];
		final tails: Array<String> = ['\n\n/** Doc. */\nclass K {}\n', '\n\ntypedef Next = { y:Int }\n'];
		for (opts in [null, NEVER]) for (body in bodies) for (tail in tails) {
			final source: String = 'package pkg;\n\n$body$tail';
			final text: String = canonical(source, opts);
			Assert.isTrue(text.contains('final ') && !text.contains('var '), text);
		}
	}

	@:pin('control')
	@:killer('M-PFTF-END-LAST-CHILD')
	public function testTheTerminatorOfTheLastFieldFollowsTheWholeType(): Void {
		Assert.isTrue(
			canonical('package pkg;\n\ntypedef Params = { language:String, ageGroups:Array<String> }\n')
				.contains('final ageGroups:Array<String>;'),
			'`;` after the closing angle bracket'
		);
	}

	@:pin('control')
	@:killer('M-CANON-UNPARSEABLE-LINE')
	public function testARefusedResultShowsTheEmittedLine(): Void {
		final head: String = 'package pkg;\n\ntypedef Pt = { x:Int ';
		final source: String = '$head}\n';
		final at: Int = head.length;
		switch CanonicalEdit.canonicalize(source, [{ span: new Span(at, at), text: '; y:Array<Int;> ' }], true, plugin()) {
			case Ok(text, _):
				Assert.fail(text);
			case Err(message):
				Assert.isTrue(message.contains('result does not parse'), message);
				Assert.isTrue(message.contains('emitted: typedef Pt = { x:Int ; y:Array<Int;> }'), message);
		}
	}

	/** `source` with the check's fix applied through the writer gate; the test fails on a refusal. */
	private function canonical(source: String, ?opts: String): String {
		final plugin: CachingGrammarPlugin = plugin();
		final edits: Array<FixEdit> = CheckFixture.fixRun(
			new PreferFinalTypedefFields(), [{ file: 'src/pkg/P.hx', source: source }], null, plugin
		)
			.edits;
		return switch CanonicalEdit.canonicalize(source, edits, true, plugin, opts) {
			case Ok(text, _): text;
			case Err(message):
				Assert.fail(message);
				'';
		}
	}

	private static function plugin(): CachingGrammarPlugin {
		return new CachingGrammarPlugin(new HaxeQueryPlugin());
	}

}
