package unit.dev;

import dev.MutantOperators.Mutant;
import dev.MutationArm;
import dev.MutationAuto;
import dev.MutationReach;
import dev.MutationSchemaBuild;
import devkit.Cmd.cmd;
import devkit.Result;
import haxe.Exception;
import haxe.ds.Either;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/** Why a generated mutant did not run, and what the row of the slice gate says and answers when some did not. */
@:nullSafety(Strict) final class MutationNotRunTest extends Test {

	/** A cut whose copy compiles, and does not type where the build embeds its module in a macro. */
	private static final UNTYPED_CUT: { select: String, find: String, by: String } = {
		select: 'p',
		find: 'return 5',
		by: 'return #if macro "" #else 0 #end'
	};

	/**
	 * A cut of an inline member that does not compile is an error in its own copy alone: inlined, the copy would report it at
	 * each place that calls the member as well, and every arm of those files would lose its copy.
	 */
	@:pin('control')
	@:killer('M-SCHEMA-INLINE-KEPT')
	public function testABadCutOfAnInlineMemberNamesItsOwnCopyAlone(): Void {
		final source: String = [
			'@:nullSafety(Strict) final class Cuts {',
			'\tpublic static function main() {}',
			'\tpublic static inline function f(s: Null<String>): Bool {',
			'\t\treturn s == null || s.length > 0;',
			'\t}',
			'\tpublic static function g(s: Null<String>): Bool {',
			'\t\treturn f(s);',
			'\t}',
			'}',
			''
		].join('\n');
		TempDir.with(dir -> {
			File.saveContent(dir.file('Cuts.hx'), source);
			File.saveContent(dir.file('f.new'), source.replace('s == null || ', ''));
			File.saveContent(dir.file('g.new'), source.replace('return f(s)', 'return true'));
			File.saveContent(dir.file('same.new'), source.replace('> 0', '>= 0'));
			final tree: String = Path.directory(dir.file('Cuts.hx'));
			final placed: String = MutationSchemaBuild.composePlan(
				tree, '1\tCuts.hx\tFnMember:f\tf.new\n2\tCuts.hx\tFnMember:g\tg.new\n3\tCuts.hx\tFnMember:f\tsame.new\n'
			);
			final compiled: Result = cmd('haxe -cp . -lib hxnodejs -main Cuts --no-output -js cuts.js').at(tree).run();
			Assert.isFalse(compiled.ok);
			Assert.same([{
				id: 1,
				loss: NotCompiled('Null safety: Cannot access "length" of a nullable value.')
			}], MutationSchemaBuild.culprits(placed, compiled.err));
		});
	}

	/**
	 * A range most of whose mutants nothing ran does not pass, and its totals line says so.
	 */
	@:pin('control')
	@:killer('M-AUTO-UNCHECKED-PASSES', 'M-AUTO-MOST-UNRUN-UNSAID')
	public function testARangeThatLostMostOfItsMutantsDoesNotPass(): Void {
		final outcomes: Array<AutoOutcome> = [killed(1)].concat([ for (line in 2...10) ended(line, Left(NoForm('a constructor'))) ]);
		final report: AutoReport = MutationAuto.report(outcomes, [], []);
		Assert.equals(1, report.status);
		Assert.stringContains(
			'total: 9 mutant(s), 1 killed (0 hung), 0 survived, 0 accepted, 0 equivalent, 0 not compiled, 0 left to an arm, 8 unchecked, '
			+ '0 error; MOST DID NOT RUN; needs a declared arm: a.B.f',
			report.lines.join('\n')
		);
	}

	/**
	 * One composed build of a cut of each kind: a cut that does not compile is named with the compiler's message, one no copy
	 * can stand for with the reason, and an inline member and an expression body run.
	 */
	@:pin('control')
	@:killer('M-SCHEMA-EXPRESSION-BODY-REFUSED', 'M-SCHEMA-BUILD-COMPILE-TIME-LOSS-UNSAID', 'M-SCHEMA-BUILD-DROPPED-UNSAID')
	public function testTheComposedBuildSaysWhyEachCutHasNoCopy(): Void {
		final source: String = [
			'@:nullSafety(Strict) final class Cuts {',
			'\tpublic static function main() atCompileTime();',
			'\tpublic function new() {',
			'\t\ttrace(1);',
			'\t}',
			'\tpublic static inline function f(s: String): Bool {',
			'\t\treturn s.length > 0;',
			'\t}',
			'\tpublic static function g(s: Null<String>): Bool {',
			'\t\treturn s == null || f(s);',
			'\t}',
			'\tpublic static function h(): Int return 3;',
			'\tpublic static function m(): Int {',
			'\t\treturn 4;',
			'\t}',
			'\tmacro static function atCompileTime() {',
			'\t\tm();',
			'\t\treturn macro null;',
			'\t}',
			'}',
			''
		].join('\n');
		TempDir.with(dir -> {
			final tree: String = plannedTree(dir, source, [
				{ select: 'f', find: '> 0', by: '>= 0' },
				{ select: 'g', find: 's == null || f(s)', by: 'f(s)' },
				{ select: 'new', find: 'trace(1);', by: '' },
				{ select: 'h', find: 'return 3', by: 'return 0' },
				{ select: 'm', find: 'return 4', by: 'return 0' }
			]);
			final built: ComposedBuild = MutationSchemaBuild.buildIn(dir.path, tree);
			Assert.isTrue(built.ready);
			final ids: Map<String, Int> = MutationSchemaBuild.copiesOf(File.getContent(dir.file('map')));
			Assert.same([1, 4], [ for (i in 1...6) if (ids.exists('auto.$i')) i ]);
			switch built.losses[2] {
				case NotCompiled(message):
					Assert.isTrue(message.startsWith('Null safety: Cannot pass nullable value'), message);
				case other:
					Assert.fail('the cut that does not compile is $other');
			}
			Assert.same(NoForm('a constructor'), built.losses[3]);
			Assert.same(NoForm('the build itself calls its member, so the cut could change what was compiled'), built.losses[5]);
		});
	}

	/** A copy the build embeds as text, which does not type as a macro there, is lost for that reason and not for its cut. */
	@:pin('control')
	@:killer('M-SCHEMA-BUILD-EMBEDDED-LOSS-BLAMED')
	public function testAnEmbeddedCopyThatDoesNotTypeAsAMacroIsNotTheCutsOwnError(): Void {
		final built: ComposedBuild = embeddedBuild([UNTYPED_CUT], []);
		Assert.isTrue(built.ready);
		Assert.same(NoForm('its module, which the build embeds as text, does not type as a macro'), built.losses[1]);
	}

	/** The build leaves its verdict for the tracks that wait on it and no work tree, and says a word only when it failed. */
	public function testABuildLeavesItsVerdictAndNoWorkTree(): Void {
		TempDir.with(dir -> {
			final repo: String = plannedTree(
				dir, 'class Cuts {\n\tpublic static function main() {}\n\tpublic static function h(): Int return 3;\n}\n',
				[{ select: 'h', find: 'return 3', by: 'return 0' }]
			);
			function assertRun(state: String, said: String): Void {
				Assert.equals(
					said, CliFixture.captureStdout(() -> Assert.equals(0, MutationSchemaBuild.run(repo, dir.path, 'HEAD'))).trim()
				);
				Assert.equals(state, File.getContent(dir.file('state')).trim());
				Assert.isFalse(FileSystem.exists(dir.file('tree')));
				Assert.equals(1, cmd('git worktree list').at(repo).check().out.trim().split('\n').length);
			}
			assertRun('ready', '');
			File.saveContent(Path.join([repo, 'test-js-common.hxml']), '-main MissingFixture\n');
			LiveGitTree.commit(repo, 'break the build');
			assertRun('failed', 'the composed build failed: every arm builds its own');
		});
	}

	/** A mutant whose own cut does not compile is named with the compiler's message, counted apart, and fails nothing. */
	@:pin('control')
	@:killer('M-AUTO-NOT-COMPILED-AS-NOT-RUN')
	public function testACutThatDoesNotCompileIsCountedApartAndFailsNothing(): Void {
		final report: AutoReport = MutationAuto.report([killed(1), ended(2, Left(NotCompiled('Void should be Bool')))], [], []);
		Assert.equals(0, report.status);
		Assert.equals('  NO-COMPILE condition-false      line 2  a.B#f@IfExpr:2  does not compile: Void should be Bool', report.lines[1]);
		Assert.stringContains('1 not compiled, 0 left to an arm, 0 unchecked, 0 error', report.lines[0]);
	}

	/** One unchecked mutant fails the run and names its member; a control-only mutant, which its pin's proof answers for, does not. */
	@:pin('control')
	@:killer('M-AUTO-UNCHECKED-PASSES')
	public function testOneUncheckedMutantFailsTheRunAndNamesItsMember(): Void {
		final lost: AutoOutcome = ended(3, Left(NoForm('a constructor')));
		final outcomes: Array<AutoOutcome> = [killed(1), killed(2), lost];
		final report: AutoReport = MutationAuto.report(outcomes, [], []);
		Assert.equals(1, report.status);
		Assert.equals('  NOT-RUN    condition-false      line 3  a.B#f@IfExpr:3  no composed form: a constructor', report.lines[1]);
		final total: String = report.lines.join('\n');
		Assert.stringContains('1 unchecked, 0 error; needs a declared arm: a.B.f', total);
		Assert.isFalse(total.contains('MOST DID NOT RUN'), total);
		final control: AutoReport = MutationAuto.report(outcomes, [], [], [lost.mutant]);
		Assert.equals(0, control.status);
		Assert.isFalse(control.lines.join('\n').contains('needs a declared arm'));
	}

	/** An unchecked mutant is left to the arms that cut its own member; an arm of another member, or a survivor, is not excused. */
	@:pin('control')
	@:killer('M-AUTO-ARM-UNREAD', 'M-AUTO-ARM-EXCUSES-SURVIVOR', 'M-AUTO-MOST-UNRUN-UNSAID')
	public function testAnUncheckedMutantIsLeftToTheArmsOfItsMember(): Void {
		final armed: Map<String, Array<String>> = MutationAuto.armsByMember([
			{ key: 'M-ONE', text: '{"name":"M-ONE","type":"a.B","method":"f"}' },
			{ key: 'M-TWO', text: '{"name":"M-TWO","type":"a.B","method":"f"}' },
			{ key: 'M-OTHER', text: '{"name":"M-OTHER","type":"a.B","method":"g"}' }
		]);
		final lost: AutoOutcome = ended(3, Left(NoForm('a constructor')));
		final left: AutoOutcome = MutationAuto.leftToArm(lost, armed);
		Assert.equals(MutationAuto.BY_ARM, left.verdict);
		Assert.equals('no composed form: a constructor; cut by M-ONE, M-TWO', left.detail);
		final report: AutoReport = MutationAuto.report([left], [], []);
		Assert.equals(0, report.status);
		Assert.stringContains('1 left to an arm, 0 unchecked, 0 error; MOST DID NOT RUN', report.lines.join('\n'));
		Assert.isFalse(MutationAuto.report([killed(1), left], [], []).lines.join('\n').contains('MOST DID NOT RUN'), 'half is not most');
		final others: Map<String, Array<String>> = ['a.B.g' => ['M-OTHER']];
		Assert.equals(MutationAuto.NOT_RUN, MutationAuto.leftToArm(lost, others).verdict);
		final survivor: AutoOutcome = MutationAuto.tracked(mutant(4), { verdict: MutationAuto.SURVIVED, detail: '' });
		Assert.equals(MutationAuto.SURVIVED, MutationAuto.leftToArm(survivor, armed).verdict);
	}

	/** An error in a copy is the cut's own only while the member's copy without the cut compiles. */
	@:pin('control')
	@:killer('M-AUTO-IDENTITY-LOSS-IGNORED')
	public function testAnErrorTheUncutCopyHasTooIsNotTheCutsOwn(): Void {
		final own: CopyLoss = NotCompiled('x');
		Assert.same(Left(own), MutationAuto.copyIn(null, 1, 9, [1 => own]));
		switch MutationAuto.copyIn(null, 1, 9, [1 => own, 9 => NotCompiled('y')]) {
			case Left(NoForm(why)):
				Assert.isTrue(why.endsWith('does not compile either: y'), why);
			case other:
				Assert.fail('the cut is blamed: $other');
		}
		Assert.same(Right(7), MutationAuto.copyIn(7, 1, 9, []));
		Assert.same(Left(NoForm(MutationReach.MACRO_CODE)), MutationAuto.copyIn(null, null, null, []), 'a file no build composes');
	}

	/**
	 * Every compile of a composed build runs under the lease it was given: the build, and the check of the copies it embeds, which
	 * is made again over the recomposed tree while a copy is left and spares those that type.
	 */
	@:pin('control')
	@:killer('M-SCHEMA-BUILD-COMPILE-UNLEASED')
	public function testEachCompileOfAComposedBuildRunsUnderItsLease(): Void {
		final alone: Array<String> = [];
		Assert.isTrue(embeddedBuild([UNTYPED_CUT], alone).ready);
		Assert.same(['build', 'check', 'build'], alone);
		final beside: Array<String> = [];
		final built: ComposedBuild = embeddedBuild([UNTYPED_CUT, { select: 'q', find: 'return 6', by: 'return 0' }], beside);
		Assert.isTrue(built.ready);
		Assert.same(['build', 'check', 'check', 'build', 'check'], beside);
		Assert.same([1], [ for (id in built.losses.keys()) id ]);
	}

	private static function mutant(line: Int): Mutant {
		return {
			address: { type: 'a.B', member: 'f', site: 'IfExpr:$line' },
			mutator: 'condition-false',
			line: line,
			find: 'a',
			replace: 'b'
		};
	}

	private static function killed(line: Int): AutoOutcome {
		return MutationAuto.tracked(mutant(line), { verdict: MutationAuto.KILLED, detail: '' });
	}

	/** The end, before any run, of the mutant at `line` whose copy is `copy`. */
	private static function ended(line: Int, copy: Either<CopyLoss, Int>): AutoOutcome {
		final target: ArmTarget = {
			type: 'a.B',
			method: 'f',
			file: 'src/a/B.hx',
			selector: 'FnMember:f',
			failure: null
		};
		return MutationAuto.unrun(mutant(line), target, copy, null, '') ?? throw new Exception('the mutant runs');
	}

	/** A repository holding `source` as `src/Cuts.hx`, and in `dir` the plan of one arm per cut, numbered from 1. */
	private static function plannedTree(dir: TempDir, source: String, cuts: Array<{ select: String, find: String, by: String }>): String {
		final tree: String = LiveGitTree.make(dir);
		FileSystem.createDirectory(Path.join([tree, 'src']));
		File.saveContent(Path.join([tree, 'src/Cuts.hx']), source);
		File.saveContent(Path.join([tree, 'test-js-common.hxml']), '-cp src\n-lib hxnodejs\n-main Cuts\n');
		LiveGitTree.commit(tree, 'fixture');
		for (i => cut in cuts) File.saveContent(dir.file('$i.new'), source.replace(cut.find, cut.by));
		File.saveContent(
			dir.file('plan'), [ for (i => cut in cuts) '${i + 1}\tsrc/Cuts.hx\tFnMember:${cut.select}\t${dir.file('$i.new')}\n' ].join('')
		);
		File.saveContent(dir.file('names'), [ for (i in 1...cuts.length + 1) '$i auto.$i\n' ].join(''));
		return tree;
	}

	/** The composed build of `cuts` in a module the build embeds as text, each compile it leases named in `leased`. */
	private static function embeddedBuild(cuts: Array<{ select: String, find: String, by: String }>, leased: Array<String>): ComposedBuild {
		final source: String = [
			'class Cuts {',
			'\tpublic static function main() trace(Embed.text());',
			'\tpublic static function p(): Int {',
			'\t\treturn 5;',
			'\t}',
			'\tpublic static function q(): Int {',
			'\t\treturn 6;',
			'\t}',
			'}',
			''
		].join('\n');
		final embed: String = [
			'class Embed {',
			'\tpublic static macro function text() {',
			'\t\treturn macro $$v{sys.io.File.getContent("src/Cuts.hx")};',
			'\t}',
			'}',
			''
		].join('\n');
		return TempDir.with(dir -> {
			final tree: String = plannedTree(dir, source, cuts);
			File.saveContent(Path.join([tree, 'src/Embed.hx']), embed);
			LiveGitTree.commit(tree, 'embed');
			MutationSchemaBuild.buildIn(dir.path, tree, command -> {
				leased.push(command.argv.contains('AnyparseSchemaCheck') ? 'check' : 'build');
				command;
			});
		});
	}

}
