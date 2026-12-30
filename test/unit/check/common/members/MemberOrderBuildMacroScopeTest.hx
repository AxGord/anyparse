package unit.check.common.members;

import anyparse.check.LintConfig;
import anyparse.check.common.members.MemberOrder;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CanonicalEdit;

/**
 * The build-macro gate of `member-order --fix` reads the run's whole scope, not only the linted files: the interface that
 * carries the build macro stands in a file, or in a library, that a one-file run does not cover.
 */
class MemberOrderBuildMacroScopeTest extends Test {

	private static inline final BUILT: String =
		'class C implements Declarator {\n\t@:arg private var size: Int;\n\n\t@:arg public var name: String;\n}\n';

	private static final BUILDER: String = '@:autoBuild(B.build()) interface Declarator {}\n';

	@:pin('control')
	@:killer('M-MO-MACRO-REPORT-SCOPE')
	public function testAnInterfaceOutsideTheLintedFileKeepsTheOrder(): Void {
		for (inLibrary in [false, true]) {
			final fixed: String = fixedBeside(BUILDER, inLibrary);
			Assert.isTrue(fixed.indexOf('size') < fixed.indexOf('name'), fixed);
		}
	}

	/** An interface that builds nothing pins nothing. */
	public function testAPlainInterfaceStillSorts(): Void {
		final fixed: String = fixedBeside('interface Declarator {}\n', false);
		Assert.isTrue(fixed.indexOf('name') < fixed.indexOf('size'), fixed);
	}

	/** The macro pins the order of the annotated members alone, so a reorder that keeps it is made. */
	public function testAMacroBuiltTypeSortsItsOtherMembers(): Void {
		final src: String = 'class C implements Declarator {\n\t@:arg public var name: String;\n\n\t@:arg private var size: Int;\n\n'
			+ '\tpublic function run(): Void {}\n\n\tprivate var late: Int;\n}\n';
		final fixed: String = fixedBeside(BUILDER, false, src);
		Assert.isTrue(fixed.indexOf('late') < fixed.indexOf('run'), fixed);
		Assert.isTrue(fixed.indexOf('name') < fixed.indexOf('size'), fixed);
	}

	private function fixedBeside(builder: String, inLibrary: Bool, src: String = BUILT): String {
		final report: Array<{ file: String, source: String }> = [{ file: 'C.hx', source: src }];
		final other: Array<{ file: String, source: String }> = [{ file: 'Declarator.hx', source: builder }];
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.setResolutionScope(
			{ declared: true, sources: () -> { report: report, projectRoots: inLibrary ? [] : other, library: new LibrarySources(other) } }
		);
		final config: LintConfig = LintConfig.parse('{}');
		final check: MemberOrder = new MemberOrder();
		check.setConfigResolver(_ -> config);
		final found: Array<Violation> = CheckFixture.violationsIn(check, report, plugin);
		return CanonicalEdit.applyEdits(src, check.fix(src, found, plugin, CheckFixture.index(report, plugin)));
	}

}
