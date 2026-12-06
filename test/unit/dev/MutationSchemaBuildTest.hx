package unit.dev;

import dev.MutationSchemaBuild;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/**
 * The composed build: its plan composed into the tree in place, and its three readings — which arms a failed compile
 * names (so they are left out and the rest built again), which arms the build embeds as text, and the `--macro` calls that
 * type those modules in the macro context.
 */
@:nullSafety(Strict) final class MutationSchemaBuildTest extends Test {

	/** Two arms composed into one file (copies at 50-60 and 61-70, dispatched from 10 and 20), one into another. */
	private static inline final PLACEMENTS: String = '1\tok\tsrc/a/B.hx\t10\t50\t60\tB\n'
		+ '2\tok\tsrc/a/B.hx\t20\t61\t70\tB\n'
		+ '3\tok\tsrc/a/C.hx\t5\t30\t40\tCHelper\n'
		+ '4\tskip\tsrc/a/D.hx\tnot composed\n';

	@:pin('control')
	@:killer('M-SCHEMA-BUILD-EMBEDDED-ROOT-KEPT')
	public function testAnEmbeddedModuleOfToolCodeIsNamedWithoutItsClassPath(): Void {
		Assert.same(['--macro', 'dev.E.__mutOn(0)'], MutationSchemaBuild.embeddedMacros('5\tok\ttools/src/dev/E.hx\t5\t30\t40\tE\n', [5]));
	}

	public function testAnErrorInACopyOrOnItsDispatchNamesThatArm(): Void {
		Assert.same([2], MutationSchemaBuild.culprits(PLACEMENTS, 'src/a/B.hx:65: characters 1-2 : Unknown identifier : x\n'));
		Assert.same([1], MutationSchemaBuild.culprits(PLACEMENTS, './src/a/B.hx:10: characters 1-2 : Type not found\n'));
	}

	public function testAnErrorElsewhereInAComposedFileNamesEveryArmOfIt(): Void {
		Assert.same(
			[1, 2, 3], MutationSchemaBuild.culprits(PLACEMENTS, 'src/a/B.hx:3: characters 1-2 : x\nsrc/a/C.hx:35: lines 35-36 : y\n')
		);
		Assert.same(
			[], MutationSchemaBuild.culprits(PLACEMENTS, 'src/a/E.hx:3: characters 1-2 : x\nno position here\n'),
			'a file no arm is composed into'
		);
	}

	public function testAnEmbeddedArmIsFoundByItsDispatchLineInTheOutput(): Void {
		final plan: String = '1\tsrc/a/B.hx\tFnMember:run\t/w/A.new\n2\tsrc/a/B.hx\tFnMember:walk\t/w/B.new\n';
		final output: String =
			'x = "if (__mutOn(2)) return __mut2_walk(a);"; if (B.__mutOn(1)) return B.__mut1_run(a);\n"(__mutOn(9)) return __mut9_other("';
		Assert.same(
			[2], MutationSchemaBuild.embedded(plan, output), 'compiled code spells the call another way; an unplanned id is no arm'
		);
	}

	public function testAnEmbeddedModuleIsTypedThroughItsOwnerType(): Void {
		Assert.same(
			['--macro', 'a.B.__mutOn(0)', '--macro', 'a.C.CHelper.__mutOn(0)'], MutationSchemaBuild.embeddedMacros(PLACEMENTS, [3, 2, 1])
		);
		Assert.same([], MutationSchemaBuild.embeddedMacros(PLACEMENTS, [4]), 'a skipped arm is no copy');
	}

	public function testAPlanIsComposedIntoItsTreeInPlace(): Void {
		final tree: String = planTree();
		CliFixture.always(CliFixture.removeDir.bind(tree), () -> {
			final placements: String = MutationSchemaBuild.composePlan(tree, '1\tA.hx\tFnMember:f\tA.new\n');
			Assert.isTrue(placements.startsWith('1\tok\tA.hx\t'), 'the arm is placed: $placements');
			Assert.isTrue(File.getContent('$tree/A.hx').contains('__mut1_f'), 'the tree file is rewritten with the copy');
		});
	}

	@:pin('control')
	@:killer('M-MUTATION-PLAN-ID-PREFIX-PARSE')
	public function testAPlanIdWithTrailingTextIsRefused(): Void {
		final tree: String = planTree();
		CliFixture.always(CliFixture.removeDir.bind(tree), () -> {
			Assert.raises(MutationSchemaBuild.composePlan.bind(tree, '1x\tA.hx\tFnMember:f\tA.new\n'));
			Assert.isFalse(File.getContent('$tree/A.hx').contains('__mut'), 'a refused plan composes nothing');
		});
	}

	/** A copy's compiled JS is cut from its name to the brace closing at its header's indentation, its name put back. */
	@:pin('control')
	@:killer('M-SCHEMA-COPY-FIRST-BRACE')
	public function testACopysCompiledJsIsCutAtItsOwnClosingBraceWithItsNamePutBack(): Void {
		final output: String = [
			'a_B.__mut1_f = function(x) {',
			'\tif(x) {',
			'\t\treturn "}";',
			'\t}',
			'\treturn 0;',
			'};',
			'a_C.prototype = {',
			'\tg: function() {',
			'\t}',
			'\t,__mut2_h: function(y) {',
			'\t\treturn y;',
			'\t}',
			'};',
			''
		].join('\n');
		Assert.equals('f = function(x) {\n\tif(x) {\n\t\treturn "}";\n\t}\n\treturn 0;\n}', MutationSchemaBuild.copyOf(output, 1, 'f'));
		Assert.equals('h: function(y) {\n\t\treturn y;\n\t}', MutationSchemaBuild.copyOf(output, 2, 'h'), 'an instance method');
		Assert.isNull(MutationSchemaBuild.copyOf(output, 3, 'f'));
	}

	/** The map names each arm's copy by the arm; a line without an id names none. */
	@:pin('control')
	@:killer('M-SCHEMA-BUILD-COPIES-KEYED')
	public function testTheMapNamesEachArmsCopyAndALineWithoutAnIdNone(): Void {
		final ids: Map<String, Int> = MutationSchemaBuild.copiesOf('auto.1 3\nauto.2 x\n\nM-X 7\n');
		Assert.equals(3, ids['auto.1']);
		Assert.equals(7, ids['M-X']);
		Assert.isNull(ids['auto.2']);
	}

	/** A plan of one composable arm: the file and its cut copy, written under a fresh tree. */
	private static function planTree(): String {
		final source: String = 'class A {\n\tpublic function f(): Int {\n\t\treturn 1;\n\t}\n}\n';
		return CliFixture.writeDir('schema_plan', [
			{ name: 'A.hx', source: source },
			{ name: 'A.new', source: source.replace('return 1;', 'return 2;') }
		]);
	}

}
