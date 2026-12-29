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

	/** An error in a copy is its cut's own, whatever else the round says; one on a switch line says nothing about the cut. */
	@:pin('control')
	@:killer('M-SCHEMA-BUILD-OWN-ERROR-LOST')
	public function testAnErrorInACopyIsItsCutsOwnAndOneOnItsSwitchLineIsNot(): Void {
		Assert.same(
			[{ id: 2, loss: NotCompiled('Unknown identifier : x') }],
			MutationSchemaBuild.culprits(
				PLACEMENTS,
				'src/a/B.hx:65: characters 1-2 : Unknown identifier : x\nsrc/a/B.hx:65: characters 1-2 : ... For function argument \'a\'\n'
			)
		);
		Assert.same([{
			id: 1,
			loss: NoForm('the switch line of its member does not compile in the composed build: Type not found')
		}], MutationSchemaBuild.culprits(PLACEMENTS, './src/a/B.hx:10: characters 1-2 : Type not found\n'));
	}

	/** A copy owns its first and its last line, and an error outside it, whichever comes first, leaves its own standing. */
	public function testACopyOwnsItsOuterLinesAndItsOwnErrorStands(): Void {
		for (line in [61, 70])
			Assert.same(
				[{ id: 2, loss: NotCompiled('y') }], MutationSchemaBuild.culprits(PLACEMENTS, 'src/a/B.hx:$line: characters 1-2 : y\n')
			);
		Assert.same([
			{ id: 1, loss: NoForm('line 3 of its file, outside every copy, does not compile in the composed build: x') },
			{ id: 2, loss: NotCompiled('y') }
		], MutationSchemaBuild.culprits(PLACEMENTS, 'src/a/B.hx:65: characters 1-2 : y\nsrc/a/B.hx:3: characters 1-2 : x\n'));
	}

	/** A standing warning of a composed file names none of its arms. */
	@:pin('control')
	@:killer('M-BUILD-FAILURE-WARNING-AS-ERROR')
	public function testAWarningInAComposedFileNamesNoArm(): Void {
		Assert.same([3], idsOf('src/a/B.hx:3: characters 1-2 : Warning : typo\nsrc/a/C.hx:35: lines 35-36 : y\n'));
	}

	/** An error outside every copy names every arm of its file, none of them for its own cut but the one that failed as well. */
	@:pin('control')
	@:killer('M-SCHEMA-BUILD-LOST-AS-OWN')
	public function testAnErrorElsewhereInAComposedFileNamesEveryArmOfIt(): Void {
		Assert.same([1, 2, 3], idsOf('src/a/B.hx:3: characters 1-2 : x\nsrc/a/C.hx:35: lines 35-36 : y\n'));
		Assert.same([], idsOf('src/a/E.hx:3: characters 1-2 : x\nno position here\n'), 'a file no arm is composed into');
		final outside: String = 'line 3 of its file, outside every copy, does not compile in the composed build: x';
		Assert.same(
			[{ id: 1, loss: NoForm(outside) }, { id: 2, loss: NotCompiled('y') }],
			MutationSchemaBuild.culprits(PLACEMENTS, 'src/a/B.hx:3: characters 1-2 : x\nsrc/a/B.hx:65: characters 1-2 : y\n')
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

	/** The ids of the arms the compile log `log` names over `PLACEMENTS`. */
	private static function idsOf(log: String): Array<Int> {
		return MutationSchemaBuild.culprits(PLACEMENTS, log).map(culprit -> culprit.id);
	}

}
