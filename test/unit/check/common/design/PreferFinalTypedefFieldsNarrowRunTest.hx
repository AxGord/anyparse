package unit.check.common.design;

import anyparse.check.SourceEntry;
import anyparse.check.common.design.PreferFinalTypedefFields;
import anyparse.query.CachingGrammarPlugin;

/**
 * `prefer-final-typedef-fields` on a run that lints a part of the project: the evidence that keeps a typedef writable is read over
 * the whole project, so a one-file run reports what a whole run reports for that file and nothing more.
 */
class PreferFinalTypedefFieldsNarrowRunTest extends Test {

	private static final PT: SourceEntry = { file: 'src/pkg/Pt.hx', source: 'package pkg;\n\ntypedef Pt = { x:Int, y:Int }\n' };

	@:pin('control')
	@:killer('M-PFTF-EVIDENCE-OF-THE-RUN')
	public function testAWriteInAFileOutsideTheRunKeepsTheTypedef(): Void {
		Assert.same([], narrow(user('p:Pt', 'p.x = 3;')));
		Assert.same([], narrow(user('p:Pt', 'Reflect.setField(p, "x", 3);')));
	}

	@:pin('control')
	@:killer('M-PFTF-EVIDENCE-OF-THE-RUN')
	public function testConditionalCodeOutsideTheRunKeepsTheTypedef(): Void {
		Assert.same([], narrow(user('p:Pt', '#if never_defined final q:Pt = p; #end')));
	}

	@:pin('control')
	@:killer('M-PFTF-EVIDENCE-OF-THE-RUN')
	public function testAnInlineStructureTypeOutsideTheRunKeepsTheTypedef(): Void {
		Assert.same([], narrow(user('w:{x:Int, y:Int}', '')));
	}

	@:pin('guard')
	public function testAProjectWithNoEvidenceKeepsTheFinding(): Void {
		Assert.same([PT.file], narrow(user('p:Pt', 'final a:Int = p.x + p.y;')));
	}

	@:pin('guard')
	public function testATypedefOutsideTheRunIsNotReported(): Void {
		Assert.same([PT.file], narrow({ file: 'src/pkg/Other.hx', source: 'package pkg;\n\ntypedef Other = { a:Int, b:Int }\n' }));
	}

	@:pin('control')
	@:killer('M-PFTF-READS-PROJECT-FOR-NOTHING')
	@:killer('M-PFTF-ANY-DECL')
	public function testARunWithNoOpenTypedefNeverReadsTheProject(): Void {
		Assert.equals(0, projectReads('package pkg;\n\nclass Pt {}\n'));
		Assert.equals(0, projectReads('package pkg;\n\nabstract Pt({x:Int, y:Int}) {}\n'));
		Assert.equals(0, projectReads('package pkg;\n\ntypedef Pt = { final x:Int; final y:Int; }\n'));
		Assert.isTrue(projectReads(PT.source) > 0);
	}

	/** A project root that did not match leaves the project incomplete, but a write in one that did is still evidence. */
	@:pin('control')
	@:killer('M-PFTF-EVIDENCE-COMPLETE-ONLY')
	public function testAWriteInAMatchedRootKeepsTheTypedefWhenAnotherRootMatchedNothing(): Void {
		Assert.same([], narrow(user('p:Pt', 'p.x = 3;'), false));
	}

	/** The files a run over the typedef's file alone reports, one per finding, in a project whose declared roots hold `outside`. */
	private static function narrow(outside: SourceEntry, allMatched: Bool = true): Array<String> {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.setResolutionScope({ declared: true, sources: () -> scopeOf([PT], [outside], allMatched) });
		return CheckFixture.violationsIn(new PreferFinalTypedefFields(), [PT], plugin).map(v -> v.file);
	}

	/** A class of package `app` whose one method takes `params` and runs `body`. */
	private static function user(params: String, body: String): SourceEntry {
		return {
			file: 'src/app/User.hx',
			source: 'package app;\n\nimport pkg.Pt;\n\nclass User {\n\tpublic static function f($params):Void {\n\t\t$body\n\t}\n}\n'
		};
	}

	/** How many times a run over the one file `source` asks for the project's sources. */
	private static function projectReads(source: String): Int {
		var reads: Int = 0;
		final file: SourceEntry = { file: PT.file, source: source };
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.setResolutionScope({
			declared: true,
			sources: () -> {
				reads++;
				return scopeOf([file], [], true);
			}
		});
		new PreferFinalTypedefFields().run([file], plugin);
		return reads;
	}

	/** The scope of a run over `report` whose declared roots hold `roots`, every one of them matched or not. */
	private static function scopeOf(report: Array<SourceEntry>, roots: Array<SourceEntry>, allMatched: Bool): ResolutionSources {
		return {
			report: report,
			projectRoots: roots,
			library: new LibrarySources(roots),
			rootsMatched: true,
			rootsAllMatched: allMatched
		};
	}

}
