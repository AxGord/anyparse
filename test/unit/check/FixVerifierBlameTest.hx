package unit.check;

import anyparse.check.FixVerifier;
import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.OracleRounds;
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.runtime.Span;
import unit.cli.CliFixture;

using StringTools;

#if (sys || nodejs)
import sys.io.File;
#end

/**
 * What `FixVerifier` asks again of a file a rejected batch blamed. The configurations up to the one whose rejection
 * decided the batch are asked first, in their order, and any answer there but a confirmation is the verdict and the
 * diagnostic the whole list gives; only a confirmation pays for the configurations after it, so nothing is kept on a
 * narrowed answer. A sole blamed file beside a rest kept whole stands in the batch's own tree and takes the batch's
 * rejection without a compile, once every configuration it lists before the rejecting one confirmed in the batch's ask.
 *
 * Three configurations share one hxml and differ by a define: `Early` is `Int` only under the FIRST one, `Mid` only under
 * the second and `Late` only under the LAST, so a candidate rewriting a literal `1` to `"x"` in such a binding is
 * rejected by that configuration alone. Every scenario drives the real compiler and skips when the host has no `haxe`.
 */
@:nullSafety(Strict) @:access(anyparse.check.FixVerifier) final class FixVerifierBlameTest extends Test {

	#if (sys || nodejs)
	private static final HXML: String = '-cp .\n-main Main\n';
	private static final MAIN: String =
		'class Main {\n\n\tstatic function main() {\n\t\tA.f();\n\t\tB.f();\n\t\tC.f();\n\t\tD.f();\n\t}\n\n}\n';
	private static final LATE: String = '#if c2\ntypedef Late = Int;\n#else\ntypedef Late = Dynamic;\n#end\n';
	private static final EARLY: String = '#if c0\ntypedef Early = Int;\n#else\ntypedef Early = Dynamic;\n#end\n';
	private static final MID: String = '#if c1\ntypedef Mid = Int;\n#else\ntypedef Mid = Dynamic;\n#end\n';
	private static final NAMES: Array<String> = ['A', 'B', 'C', 'D'];
	#end

	/**
	 * A file asked again up to the configuration that rejected its batch, here the first one, spends one compile on a
	 * rejection that configuration repeats, where asking every covering configuration spends one per configuration.
	 */
	@:pin('control')
	@:killer('M-FIXVERIFY-BLAME-ASKS-EVERY-CONFIG')
	public function testARejectionIsAskedOfTheRejectingConfigurationAlone(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		parallel(3, () -> {
			final dir: String = fixture(['Early', 'Dynamic', 'Dynamic', 'Dynamic']);
			final configs: Array<OracleConfig> = configsIn(dir);
			final narrowed: Int = CompilerOracle.invocations;
			final verdict: String = Std.string(FixVerifier.judgeAlone({
				entry: { file: '$dir/A.hx', source: holder('A', 'Early') },
				edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
				opts: null,
				fullText: rewritten('A', 'Early'),
				verifying: configs,
				rejection: null,
				settled: 0
			}, new HaxeQueryPlugin(), File.saveContent, new OracleRounds(), Alone, configs[0]));
			Assert.equals('Reverted(OracleRejected)', verdict);
			Assert.equals(1, CompilerOracle.invocations
			- narrowed, 'the first configuration, the rejecting one, alone decides a rejection');
			Assert.equals(holder('A', 'Early'), File.getContent('$dir/A.hx'), 'a rejected file is back at its input text');
			CliFixture.removeDir(dir);
			// a fresh tree, since the rejection just compiled is recorded and would answer the same candidate for free
			final again: String = fixture(['Dynamic', 'Late', 'Dynamic', 'Dynamic']);
			final full: Int = CompilerOracle.invocations;
			final unblamed: String = Std.string(FixVerifier.judgeAlone({
				entry: { file: '$again/B.hx', source: holder('B', 'Late') },
				edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
				opts: null,
				fullText: rewritten('B', 'Late'),
				verifying: configsIn(again),
				rejection: null,
				settled: 0
			}, new HaxeQueryPlugin(), File.saveContent, new OracleRounds(), Alone));
			Assert.equals('Reverted(OracleRejected)', unblamed);
			Assert.equals(3, CompilerOracle.invocations - full, 'with no blame every covering configuration is compiled');
			CliFixture.removeDir(again);
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A narrowed confirmation is no verdict: the configuration that rejected the batch accepts the file alone, a covering
	 * configuration after it still rejects it, and the file is reverted.
	 */
	@:pin('control')
	@:killer('M-FIXVERIFY-BLAME-TRUSTS-NARROW-GREEN')
	public function testANarrowedConfirmationStillAsksEveryCoveringConfiguration(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final dir: String = fixture(['Dynamic', 'Late', 'Dynamic', 'Dynamic']);
		final configs: Array<OracleConfig> = configsIn(dir);
		final verdict: String = Std.string(FixVerifier.judgeAlone({
			entry: { file: '$dir/B.hx', source: holder('B', 'Late') },
			edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
			opts: null,
			fullText: rewritten('B', 'Late'),
			verifying: configs,
			rejection: null,
			settled: 0
		}, new HaxeQueryPlugin(), File.saveContent, new OracleRounds(), Alone, configs[0]));
		Assert.equals('Reverted(OracleRejected)', verdict, 'the last configuration rejects what the first one accepts');
		Assert.equals(holder('B', 'Late'), File.getContent('$dir/B.hx'), 'a rejected file is back at its input text');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A batch the middle configuration rejects hands that configuration to each file it blamed: each blamed file is asked
	 * of the first two configurations only, after the batch and the cleared rest cost three apiece.
	 */
	@:pin('control')
	@:killer('M-FIXVERIFY-BATCH-FORGETS-REJECTING-CONFIG')
	@:killer('M-FIXVERIFY-BLAME-ASKS-EVERY-CONFIG')
	public function testTheBatchHandsItsRejectingConfigurationToTheBlamedFiles(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		parallel(3, () -> {
			final types: Array<String> = ['Mid', 'Mid', 'Dynamic', 'Dynamic'];
			final dir: String = fixture(types);
			final configs: Array<OracleConfig> = configsIn(dir);
			final rounds: OracleRounds = new OracleRounds();
			final spent: Int = CompilerOracle.invocations;
			final verdicts: Array<String> = FixVerifier.judgeBatch([ for (i => name in NAMES) {
				entry: { file: '$dir/$name.hx', source: holder(name, types[i]) },
				edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
				opts: null,
				fullText: rewritten(name, types[i]),
				verifying: configs,
				rejection: null,
				settled: 0
			} ], new HaxeQueryPlugin(), File.saveContent, rounds, Batch)
				.map(Std.string);
			Assert.equals('[Reverted(OracleRejected),Reverted(OracleRejected),Applied,Applied]', Std.string(verdicts));
			Assert.equals('[batch,cleared,alone,alone]', Std.string(rounds.spent.map(round -> round.source)));
			Assert.equals(10, CompilerOracle.invocations - spent, 'three for the batch, three for the cleared rest, two per blamed file');
			CliFixture.removeDir(dir);
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * The one file a batch blamed, beside a rest the next round kept whole, stands in the tree the batch was rejected in:
	 * it takes that rejection with no round of its own and is back at its input text.
	 */
	@:pin('control')
	@:killer('M-FIXVERIFY-BLAME-RECOMPILES-SETTLED')
	@:killer('M-FIXVERIFY-BATCH-FORGETS-REJECTING-CONFIG')
	public function testASoleBlamedFileBesideAKeptRestTakesTheBatchRejection(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final types: Array<String> = ['Int', 'Dynamic', 'Dynamic', 'Dynamic'];
		final dir: String = fixture(types);
		final configs: Array<OracleConfig> = configsIn(dir);
		final rounds: OracleRounds = new OracleRounds();
		// the candidate type is private to its module, so this local cannot spell it
		final candidates = [ for (i => name in NAMES) { // noqa: explicit-local-type
			entry: { file: '$dir/$name.hx', source: holder(name, types[i]) },
			edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
			opts: null,
			fullText: rewritten(name, types[i]),
			verifying: configs,
			rejection: null,
			settled: 0
		} ];
		final verdicts: Array<String> = FixVerifier.judgeBatch(candidates, new HaxeQueryPlugin(), File.saveContent, rounds, Batch)
			.map(Std.string);
		Assert.equals('[Reverted(OracleRejected),Applied,Applied,Applied]', Std.string(verdicts));
		Assert.equals('[batch,cleared]', Std.string(rounds.spent.map(round -> round.source)), 'no round asks the blamed file again');
		Assert.notNull(candidates[0].rejection, 'the batch rejection is the file\'s own, for the coupled-edit recovery');
		Assert.equals(holder('A', 'Int'), File.getContent('$dir/A.hx'), 'a rejected file is back at its input text');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A sole covering configuration is asked once, a confirmation included: narrowing it to itself would ask it twice. */
	public function testASoleCoveringConfigurationIsAskedOnce(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final dir: String = fixture(['Dynamic', 'Dynamic', 'Dynamic', 'Dynamic']);
		final configs: Array<OracleConfig> = configsIn(dir);
		final spent: Int = CompilerOracle.invocations;
		final verdict: String = Std.string(FixVerifier.judgeAlone({
			entry: { file: '$dir/B.hx', source: holder('B', 'Dynamic') },
			edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
			opts: null,
			fullText: rewritten('B', 'Dynamic'),
			verifying: [configs[2]],
			rejection: null,
			settled: 0
		}, new HaxeQueryPlugin(), File.saveContent, new OracleRounds(), Alone, configs[2]));
		Assert.equals('Applied', verdict);
		Assert.equals(1, CompilerOracle.invocations - spent, 'one covering configuration, one compile');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** Two covering configurations are already worth narrowing: the rejecting one alone decides its own rejection. */
	public function testTwoCoveringConfigurationsAreNarrowedToTheRejectingOne(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		parallel(3, () -> {
			final dir: String = fixture(['Early', 'Dynamic', 'Dynamic', 'Dynamic']);
			final configs: Array<OracleConfig> = configsIn(dir);
			final spent: Int = CompilerOracle.invocations;
			final verdict: String = Std.string(FixVerifier.judgeAlone({
				entry: { file: '$dir/A.hx', source: holder('A', 'Early') },
				edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
				opts: null,
				fullText: rewritten('A', 'Early'),
				verifying: [configs[0], configs[2]],
				rejection: null,
				settled: 0
			}, new HaxeQueryPlugin(), File.saveContent, new OracleRounds(), Alone, configs[0]));
			Assert.equals('Reverted(OracleRejected)', verdict);
			Assert.equals(1, CompilerOracle.invocations - spent, 'the rejecting configuration alone decides a rejection');
			CliFixture.removeDir(dir);
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A blame counts only through a configuration that covers the file: blamed through another one, or with no rejecting
	 * configuration known, a settled file is compiled alone and kept when it builds, though every configuration confirmed
	 * in the batch's ask.
	 */
	public function testABlameNoCoveringConfigurationMadeIsJudgedAlone(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final dir: String = fixture(['Dynamic', 'Late', 'Dynamic', 'Dynamic']);
		final configs: Array<OracleConfig> = configsIn(dir);
		final elsewhere: String = Std.string(FixVerifier.judgeAccused({
			entry: { file: '$dir/B.hx', source: holder('B', 'Late') },
			edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
			opts: null,
			fullText: rewritten('B', 'Late'),
			verifying: [configs[0], configs[1]],
			rejection: null,
			settled: 0
		}, '', configs[2], configs, true, new HaxeQueryPlugin(), File.saveContent, new OracleRounds()));
		Assert.equals('Applied', elsewhere, 'a configuration that does not cover the file says nothing of it');
		Assert.equals(rewritten('B', 'Late'), File.getContent('$dir/B.hx'));
		final unknown: String = Std.string(FixVerifier.judgeAccused({
			entry: { file: '$dir/C.hx', source: holder('C', 'Dynamic') },
			edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
			opts: null,
			fullText: rewritten('C', 'Dynamic'),
			// the last configuration no longer builds: B's kept candidate binds a String to its `Late`
			verifying: [configs[0], configs[1]],
			rejection: null,
			settled: 0
		}, '', null, configs, true, new HaxeQueryPlugin(), File.saveContent, new OracleRounds()));
		Assert.equals('Applied', unknown, 'a rejection no configuration is known for is no verdict on the file');
		Assert.equals(rewritten('C', 'Dynamic'), File.getContent('$dir/C.hx'));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A settled file with two edit units does not take the batch rejection whole: it is asked again, and the unit that
	 * builds is kept while the one the rejecting configuration refuses is reverted.
	 */
	public function testASettledFileOfTwoUnitsKeepsTheUnitThatBuilds(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final dir: String = fixture(['Dynamic', 'Dynamic', 'Dynamic', 'Dynamic']);
		final configs: Array<OracleConfig> = configsIn(dir);
		final two: String =
			'class B {\n\n\tpublic static var v:Late = 1;\n\n\tpublic static var w:Dynamic = 1;\n\n\tpublic static function f() {}\n\n}\n';
		File.saveContent('$dir/B.hx', two);
		final late: Int = two.indexOf('= 1;') + 2;
		final loose: Int = two.lastIndexOf('= 1;') + 2;
		final spent: Int = CompilerOracle.invocations;
		final verdict: String = Std.string(FixVerifier.judgeAccused({
			entry: { file: '$dir/B.hx', source: two },
			edits: [
				{ span: new Span(late, late + 1), text: '"x"', group: null },
				{ span: new Span(loose, loose + 1), text: '"x"', group: null }
			],
			opts: null,
			fullText: two.replace('= 1;', '= "x";'),
			verifying: configs,
			rejection: null,
			settled: 0
		}, '', configs[2], configs.slice(0, 2), true, new HaxeQueryPlugin(), File.saveContent, new OracleRounds()));
		Assert.isTrue(verdict.startsWith('Partial(1,1,'), verdict);
		Assert.isTrue(CompilerOracle.invocations > spent, 'a file of two units is compiled, not settled by the batch');
		final kept: String = File.getContent('$dir/B.hx');
		Assert.isTrue(kept.indexOf('Late = 1;') >= 0 && kept.indexOf('= "x";') >= 0, kept);
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * An unavailable answer from the configuration that rejected the batch is no verdict of its own: the configurations
	 * before it still decide, as the whole list would, so a rejection there reverts the file as compiler-judged.
	 */
	public function testAnUnavailableRejectingConfigurationLeavesTheVerdictToTheWholeList(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final dir: String = fixture(['Early', 'Dynamic', 'Dynamic', 'Dynamic']);
		final configs: Array<OracleConfig> = configsIn(dir);
		final gone: OracleConfig = {
			hxml: 'check.hxml',
			dir: dir,
			defines: ['c1'],
			unavailable: 'generation failed'
		};
		final verdict: String = Std.string(FixVerifier.judgeAlone({
			entry: { file: '$dir/A.hx', source: holder('A', 'Early') },
			edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
			opts: null,
			fullText: rewritten('A', 'Early'),
			verifying: [configs[0], gone, configs[2]],
			rejection: null,
			settled: 0
		}, new HaxeQueryPlugin(), File.saveContent, new OracleRounds(), Alone, gone));
		Assert.equals('Reverted(OracleRejected)', verdict, 'the first configuration rejects before the unavailable one answers');
		Assert.equals(holder('A', 'Early'), File.getContent('$dir/A.hx'));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * The coupled-edit recovery reads the diagnostic of the first covering configuration that rejected a file alone, so a
	 * blamed file asked again keeps it: here only the first configuration names the partner, the second (the one that
	 * rejected the batch, ahead of a third) names the file itself, and the pair lands together exactly as with no blame.
	 */
	@:pin('control')
	@:killer('M-FIXVERIFY-BLAME-SKIPS-EARLIER-CONFIGS')
	public function testABlamedFileKeepsTheDiagnosticThatNamesItsPartner(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		for (blamed in [false, true]) {
			final dir: String = CliFixture.writeDir('fixverifblame', [
				{ name: 'P.hx', source: partner('Int', '1') },
				{ name: 'B.hx', source: provider('Int', '1') },
				{ name: 'Main.hx', source: 'class Main {\n\n\tstatic function main() {\n\t\tP.v();\n\t\tB.w();\n\t}\n\n}\n' },
				{ name: 'check.hxml', source: HXML }
			]);
			final configs: Array<OracleConfig> = [ for (define in ['c0', 'c1', 'c2']) { hxml: 'check.hxml', dir: dir, defines: [define] } ];
			final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
			final rounds: OracleRounds = new OracleRounds();
			// the candidate type is private to its module, so this local cannot spell it
			final candidates = [ // noqa: explicit-local-type
				for (pair in [
					['P', partner('Int', '1'), partner('String', '"x"')],
					['B', provider('Int', '1'), provider('String', '"x"')]
				]) {
					entry: { file: '$dir/${pair[0]}.hx', source: pair[1] },
					edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
					opts: null,
					fullText: pair[2],
					verifying: configs,
					rejection: null,
					settled: 0
				}
			];
			// the verdict type is private to its module as well
			final verdicts = [ // noqa: explicit-local-type
				FixVerifier.judgeAlone(candidates[0], plugin, File.saveContent, rounds, Alone),
				FixVerifier.judgeAlone(candidates[1], plugin, File.saveContent, rounds, Alone, blamed ? configs[1] : null)
			];
			Assert.equals('[Reverted(OracleRejected),Reverted(OracleRejected)]', Std.string(verdicts), 'each edit alone breaks');
			FixVerifier.judgeCoupled(candidates, verdicts, plugin, File.saveContent, rounds);
			Assert.equals('[Applied,Applied]', Std.string(verdicts), blamed ? 'a blamed file still finds its partner' : 'no blame');
			Assert.equals(partner('String', '"x"'), File.getContent('$dir/P.hx'));
			Assert.equals(provider('String', '"x"'), File.getContent('$dir/B.hx'));
			CliFixture.removeDir(dir);
		}
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A sole blamed file settles at the round it takes the batch rejection in, so a file kept in an earlier round that its
	 * diagnostic names is no partner kept since: the rejection already saw that file's kept text, and no coupled round asks
	 * the blamed file again.
	 */
	public function testASettledBlameAsksNoCoupledRoundForAFileKeptBeforeIt(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final dir: String = fixture(['Dynamic', 'Int', 'Dynamic', 'Dynamic']);
		final configs: Array<OracleConfig> = configsIn(dir);
		final rounds: OracleRounds = new OracleRounds();
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		// the candidate type is private to its module, so this local cannot spell it
		final kept = { // noqa: explicit-local-type
			entry: { file: '$dir/A.hx', source: holder('A', 'Dynamic') },
			edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
			opts: null,
			fullText: rewritten('A', 'Dynamic'),
			verifying: configs,
			rejection: null,
			settled: 0
		};
		// the verdict type is private to its module as well
		final verdicts = [FixVerifier.judgeAlone(kept, plugin, File.saveContent, rounds, Alone)]; // noqa: explicit-local-type
		// the candidate type is private to its module, so this local cannot spell it
		final blamed = { // noqa: explicit-local-type
			entry: { file: '$dir/B.hx', source: holder('B', 'Int') },
			edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
			opts: null,
			fullText: rewritten('B', 'Int'),
			verifying: configs,
			rejection: null,
			settled: 0
		};
		final errors: String = '$dir/B.hx:3: characters 25-28 : String should be Int\n$dir/A.hx:3: characters 1-2 : see the kept file';
		verdicts.push(FixVerifier.judgeAccused(blamed, errors, configs[0], [], true, plugin, File.saveContent, rounds));
		Assert.equals('[Applied,Reverted(OracleRejected)]', Std.string(verdicts));
		final before: Int = rounds.spent.length;
		FixVerifier.judgeCoupled([kept, blamed], verdicts, plugin, File.saveContent, rounds);
		Assert.equals(before, rounds.spent.length, 'no coupled round for a partner the rejection already saw');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * An unavailable answer from the rejecting configuration, behind a first one that confirms, is the verdict the whole
	 * list gives: the file is back at its input text as unjudged, and no configuration after it is compiled, whether it
	 * would confirm or reject.
	 */
	@:pin('control')
	@:killer('M-FIXVERIFY-BLAME-UNAVAILABLE-ASKS-ON')
	public function testAnUnavailableRejectingConfigurationAfterAConfirmationIsTheVerdict(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		for (type in ['Dynamic', 'Late']) {
			final dir: String = fixture([type, 'Dynamic', 'Dynamic', 'Dynamic']);
			final configs: Array<OracleConfig> = configsIn(dir);
			final gone: OracleConfig = {
				hxml: 'check.hxml',
				dir: dir,
				defines: ['c1'],
				unavailable: 'generation failed'
			};
			final spent: Int = CompilerOracle.invocations;
			final verdict: String = Std.string(FixVerifier.judgeAlone({
				entry: { file: '$dir/A.hx', source: holder('A', type) },
				edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
				opts: null,
				fullText: rewritten('A', type),
				verifying: [configs[0], gone, configs[2]],
				rejection: null,
				settled: 0
			}, new HaxeQueryPlugin(), File.saveContent, new OracleRounds(), Alone, gone));
			Assert.equals('Reverted(OracleUnavailable(generation failed))', verdict, '$type: the unavailable answer decides');
			Assert.equals(1, CompilerOracle.invocations - spent, '$type: only the confirming first configuration is compiled');
			Assert.equals(holder('A', type), File.getContent('$dir/A.hx'), '$type: the file is back at its input text');
			CliFixture.removeDir(dir);
		}
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A sole blamed file whose configurations ahead of the one that rejected the batch all confirmed in the batch's own ask
	 * takes that rejection with no round of its own: here the first configuration confirms and the second rejects.
	 */
	@:pin('control')
	@:killer('M-ORACLE-DECISION-CONFIRMS-NOTHING')
	public function testASettledBlameBehindConfirmedConfigurationsTakesTheBatchRejection(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		parallel(1, () -> {
			final types: Array<String> = ['Mid', 'Dynamic', 'Dynamic', 'Dynamic'];
			final dir: String = fixture(types);
			final configs: Array<OracleConfig> = configsIn(dir);
			final rounds: OracleRounds = new OracleRounds();
			// the candidate type is private to its module, so this local cannot spell it
			final candidates = [ for (i => name in NAMES) { // noqa: explicit-local-type
				entry: { file: '$dir/$name.hx', source: holder(name, types[i]) },
				edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
				opts: null,
				fullText: rewritten(name, types[i]),
				verifying: configs,
				rejection: null,
				settled: 0
			} ];
			final verdicts: Array<String> = FixVerifier.judgeBatch(candidates, new HaxeQueryPlugin(), File.saveContent, rounds, Batch)
				.map(Std.string);
			Assert.equals('[Reverted(OracleRejected),Applied,Applied,Applied]', Std.string(verdicts));
			Assert.equals(
				'[batch,cleared]', Std.string(rounds.spent.map(round -> round.source)),
				'the first configuration already confirmed in the batch'
			);
			Assert.equals(holder('A', 'Mid'), File.getContent('$dir/A.hx'), 'a rejected file is back at its input text');
			CliFixture.removeDir(dir);
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A sole blamed file is asked again in its own order when the batch's ask left a configuration it lists first unasked:
	 * a kept sibling covering only the second configuration puts that one first in the batch, where it rejects naming the
	 * file alone, while the first configuration's diagnostic names the partner, and the coupled pair lands together.
	 */
	@:pin('control')
	@:killer('M-FIXVERIFY-SETTLED-TRUSTS-UNASKED-CONFIGS')
	public function testASettledBlameAsksTheConfigurationsTheBatchLeftUnasked(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		parallel(1, () -> {
			final dir: String = CliFixture.writeDir('fixverifblame', [
				{ name: 'P.hx', source: partner('Int', '1') },
				{ name: 'B.hx', source: provider('Int', '1') },
				{ name: 'K.hx', source: holder('K', 'Dynamic') },
				{ name: 'Main.hx', source: 'class Main {\n\n\tstatic function main() {\n\t\tP.v();\n\t\tB.w();\n\t\tK.f();\n\t}\n\n}\n' },
				{ name: 'check.hxml', source: HXML }
			]);
			final configs: Array<OracleConfig> = [ for (define in ['c0', 'c1']) { hxml: 'check.hxml', dir: dir, defines: [define] } ];
			final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
			final rounds: OracleRounds = new OracleRounds();
			// the candidate type is private to its module, so this local cannot spell it
			final candidates = [ // noqa: explicit-local-type
				for (spec in [
					{
						name: 'P',
						source: partner('Int', '1'),
						fullText: partner('String', '"x"'),
						verifying: configs
					},
					{
						name: 'K',
						source: holder('K', 'Dynamic'),
						fullText: rewritten('K', 'Dynamic'),
						verifying: [configs[1]]
					},
					{
						name: 'B',
						source: provider('Int', '1'),
						fullText: provider('String', '"x"'),
						verifying: configs
					}
				]) {
					entry: { file: '$dir/${spec.name}.hx', source: spec.source },
					edits: [{ span: new Span(0, 0), text: '"x"', group: null }],
					opts: null,
					fullText: spec.fullText,
					verifying: spec.verifying,
					rejection: null,
					settled: 0
				}
			];
			// the verdict type is private to its module as well
			final verdicts = [FixVerifier.judgeAlone(candidates[0], plugin, File.saveContent, rounds, Alone)] // noqa: explicit-local-type
			.concat(FixVerifier.judgeBatch(candidates.slice(1), plugin, File.saveContent, rounds, Batch));
			Assert.equals(
				'[Reverted(OracleRejected),Applied,Reverted(OracleRejected)]', Std.string(verdicts), 'each half of the pair alone breaks'
			);
			FixVerifier.judgeCoupled(candidates, verdicts, plugin, File.saveContent, rounds);
			Assert.equals('[Applied,Applied,Applied]', Std.string(verdicts), 'the blamed file still finds its partner');
			Assert.equals(partner('String', '"x"'), File.getContent('$dir/P.hx'));
			Assert.equals(provider('String', '"x"'), File.getContent('$dir/B.hx'));
			CliFixture.removeDir(dir);
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** `P`, whose `v` hands on `B.w()` under every configuration but `c1`; the coupled pair's first half. */
	private static function partner(type: String, value: String): String {
		return
			'class P {\n\n\tpublic static function v():$type {\n\t\t#if c1\n\t\treturn $value;\n\t\t#else\n\t\treturn B.w();\n\t\t#end\n'
				+ '\t}\n\n}\n';
	}

	/** `B`, whose `w` `P` reads and which under `c1` alone binds `P.v()`; the coupled pair's second half. */
	private static function provider(type: String, value: String): String {
		return 'class B {\n\n\t#if c1\n\tpublic static var k:$type = P.v();\n\t#end\n\n\tpublic static function w():$type {\n\t\treturn '
			+ '$value;\n\t}\n\n}\n';
	}

	/**
	 * Runs `body` with up to `count` compiles launched at once, so a count of launches past a rejection, and with one the
	 * order the configurations answer in, reads the same on every host.
	 */
	private static function parallel(count: Int, body: () -> Void): Void {
		final declared: Null<String> = Sys.getEnv('APQ_ORACLE_PARALLEL');
		CliFixture.always(() -> Sys.putEnv('APQ_ORACLE_PARALLEL', declared ?? ''), () -> {
			Sys.putEnv('APQ_ORACLE_PARALLEL', '$count');
			body();
		});
	}

	#if (sys || nodejs)
	/** A module binding the literal `1` under the given type. */
	private static function holder(name: String, type: String): String {
		return 'class $name {\n\n\tpublic static var v:$type = 1;\n\n\tpublic static function f() {}\n\n}\n';
	}

	/** The candidate the rewrite proposes for `holder(name, type)`. */
	private static function rewritten(name: String, type: String): String {
		return 'class $name {\n\n\tpublic static var v:$type = "x";\n\n\tpublic static function f() {}\n\n}\n';
	}

	private static function fixture(types: Array<String>): String {
		return
			CliFixture.writeDir('fixverifblame', [ for (i => name in NAMES) { name: '$name.hx', source: holder(name, types[i]) } ].concat([
				{ name: 'Late.hx', source: LATE },
				{ name: 'Early.hx', source: EARLY },
				{ name: 'Mid.hx', source: MID },
				{ name: 'Main.hx', source: MAIN },
				{ name: 'check.hxml', source: HXML }
			]));
	}

	/** The three configurations, in the order a batch asks them: `c0`, `c1`, `c2`. */
	private static function configsIn(dir: String): Array<OracleConfig> {
		return [ for (define in ['c0', 'c1', 'c2']) { hxml: 'check.hxml', dir: dir, defines: [define] } ];
	}

	private static function oracleWorks(): Bool {
		final dir: String = CliFixture.writeDir('fixverifblame', [
			{ name: 'Main.hx', source: 'class Main {\n\n\tstatic function main() {}\n\n}\n' },
			{ name: 'check.hxml', source: HXML }
		]);
		final ok: Bool = CompilerOracle.typecheck('check.hxml', dir).match(Confirmed);
		CliFixture.removeDir(dir);
		return ok;
	}
	#end

}
