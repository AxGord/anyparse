package unit.dev;

import dev.DocPointers;
import dev.SuiteImpact;
import sys.io.File;

/** Which sources a change of a document reaches: the ones that read it, not the ones whose text only points at it. */
@:nullSafety(Strict) final class DocPointersTest extends Test {

	/** The sources whose strings point a reader at a document of this repository. */
	private static final POINTING: Array<String> = ['src/anyparse/check/RuleIndex.hx', 'src/anyparse/query/ArmRecords.hx'];

	/** The tests of this repository that open a document, each with the name it spells. */
	private static final READING: Map<String, String> = [
		'test/unit/check/RuleCategoryTest.hx' => 'lint-rules.md',
		'test/unit/grammar/markdown/MarkdownCorpusTest.hx' => 'cli-query-tool.md'
	];

	@:pin('control')
	@:killer('M-DOC-POINTERS-READ-ALL')
	public function testATextAFunctionReturnsPointsAtADocumentAndReadsNone(): Void {
		pointed(
			'final out: StringBuf = new StringBuf(); out.add("# Rules\\n"); out.add("See " + "[a](docs/a.md), the rules."); return '
			+ 'out.toString();'
		);
		pointed('return \'{\\n"comment": "Cuts of \' + name + \'. Rules: docs/a.md, Arms."\\n}\';');
	}

	@:pin('control')
	@:killer('M-DOC-POINTERS-READ-ALL')
	public function testAnotherLocalOfTheBuffersNameSaysNothingAboutIt(): Void {
		pointed(
			'if (name == "") { final out: Lines = open(name); run(out); } '
			+ 'final out: StringBuf = new StringBuf(); out.add("See docs/a.md for\\nthe rules."); return out.toString();'
		);
	}

	@:pin('control')
	@:killer('M-DOC-POINTERS-ONE-LINE')
	public function testAOneLineValueMayBeAPathOrACommand(): Void {
		read('return "docs/a.md";');
		read('return "cat docs/a.md";');
		read('final out: StringBuf = new StringBuf(); out.add("cat "); out.add("-n docs/a.md"); return out.toString();');
	}

	@:pin('control')
	@:killer('M-DOC-POINTERS-NAME-ALONE')
	public function testAListOfPathsIsReadThoughItHasSeveralLines(): Void {
		read('return "docs/a.md\\ndocs/b.md\\n";');
	}

	@:pin('control')
	@:killer('M-DOC-POINTERS-BUFFER-USED')
	public function testABufferThatGoesAnywhereElseIsARead(): Void {
		read('final out: StringBuf = new StringBuf(); out.add("cat docs/a.md\\n"); run(out); return out.toString();');
		read('final out: Lines = new Lines(); out.add("cat docs/a.md\\n"); return out.toString();');
		read('final out: StringBuf = shared; out.add("cat docs/a.md\\n"); return out.toString();');
		read('final out: StringBuf = new StringBuf(); out.add("cat docs/a.md\\n"); out.runAs(name); return out.toString();');
		read('final out: StringBuf = new StringBuf(); out.add("cat docs/a.md\\n"); each([out.add, print]); return out.toString();');
		read(
			'_out.add("cat docs/a.md\\n"); return _out.toString(); }\n\tstatic final _out: StringBuf = new StringBuf();\n\t'
			+ 'static function run(): Void {'
		);
	}

	@:pin('control')
	@:killer('M-DOC-POINTERS-ANY-PIECE')
	public function testAStringHandedToACallOrANameIsARead(): Void {
		read('return File.getContent("docs/a.md");');
		read('return File.getContent("docs/a.md") + " of\\nlines";');
		read('return \'the text $${File.getContent("docs/a.md")} of\\nlines\';');
		read('return \'the text $${cmd("cat docs/a.md")} of\\nlines\';');
		read('return cmd("git ls-files docs/a.md README\\n");');
		read('final script: String = "cat docs/a.md\\nexit 0"; return script;');
	}

	@:pin('guard')
	public function testAModuleThatPointsAndReadsIsReached(): Void {
		read('if (name == "") return "See docs/a.md for\\nthe rules."; return File.getContent("docs/a.md");');
	}

	@:pin('control')
	@:killer('M-DOC-POINTERS-ANY-FILE')
	public function testAFileThatIsNoDocumentIsNamedToBeUsed(): Void {
		Assert.same(['unit.a.HolderTest'], readers('return "-main X\\n-resource data/kit.json";', 'data/kit.json'));
	}

	@:pin('control')
	@:killer('M-DOC-POINTERS-READ-ALL')
	public function testOfTheSourcesOfThisRepositoryOnlyTheReadersOfADocumentReadIt(): Void {
		for (path in POINTING) {
			final text: String = SuiteImpact.uncommented(File.getContent(path));
			Assert.stringContains('.md', text);
			for (name in ['testing.md', 'cli-query-tool.md', 'README.md'])
				Assert.isFalse(SuiteImpact.names(DocPointers.without(text), name), '$path reads $name');
		}
		for (path => name in READING)
			Assert.isTrue(SuiteImpact.names(DocPointers.without(File.getContent(path)), name), '$path reads $name');
	}

	@:pin('control')
	@:killer('M-DOC-POINTERS-BROKEN-LOST')
	public function testASourceThatDoesNotParseStaysWhole(): Void {
		final whole: String = 'class Holder {\n\tfunction text(): String {\n\t\treturn "See docs/a.md for\\nthe rules.";\n\t}\n}';
		final broken: String = '$whole\n}';
		Assert.isFalse(SuiteImpact.names(DocPointers.without(whole), 'a.md'), 'the fixture points once it parses');
		Assert.equals(broken, DocPointers.without(broken));
	}

	private static function pointed(body: String): Void {
		Assert.same([], readers(body, 'docs/a.md'), body);
	}

	private static function read(body: String): Void {
		Assert.same(['unit.a.HolderTest'], readers(body, 'docs/a.md'), body);
	}

	/** The classes a change of `path` selects when a module's function is `body`: the one test of that module, or none. */
	private static function readers(body: String, path: String): Array<String> {
		final tree: Array<ImpactSource> = [
			{
				path: 'src/a/Holder.hx',
				text: 'package a;\nclass Holder {\n\tstatic function text(name: String): String {\n\t$body\n\t}\n}'
			},
			{ path: 'test/unit/a/HolderTest.hx', text: 'package unit.a;\nimport a.Holder;' }
		];
		return switch SuiteImpact.scope(tree, [], [path]) {
			case Selected(classes): classes;
			case WholeSuite(why), Trimmed(why, _, _): [why];
		};
	}

}
