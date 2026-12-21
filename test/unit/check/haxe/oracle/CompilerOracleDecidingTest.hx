package unit.check.haxe.oracle;

import anyparse.query.OracleProvider.OracleDecision;

/**
 * Which configuration `CompilerOracle.typecheckDeciding` names as the one that decided a covering verdict: the first
 * rejection or unavailability in list order, none for a confirmation, and none when no configuration is given.
 *
 * One hxml under two defines: `Main` binds a `String` to an `Int` only under `bad`, so the `ok` configuration confirms
 * and the `bad` one rejects. The compile scenarios drive the real compiler and skip when the host has no `haxe`.
 */
@:nullSafety(Strict) final class CompilerOracleDecidingTest extends Test {

	#if (sys || nodejs)
	private static final HXML: String = '-cp .\n-main Main\n';
	private static final MAIN: String =
		'class Main {\n\tstatic function main() {\n\t\t#if bad\n\t\tvar x:Int = "no";\n\t\ttrace(x);\n\t\t#end\n\t}\n}\n';
	#end

	/** An empty list decides nothing: no compiler is configured, and no configuration is named. */
	public function testNoConfigurationIsUnavailable(): Void {
		final decision: OracleDecision = CompilerOracle.typecheckDeciding([]);
		Assert.isTrue(decision.outcome.match(Unavailable(_)), Std.string(decision.outcome));
		Assert.isNull(decision.decidedBy);
	}

	/** Behind a confirming configuration, the rejecting one decides and is named. */
	public function testTheRejectingConfigurationDecides(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final dir: String = CliFixture.writeDir(
			'oracledeciding', [{ name: 'Main.hx', source: MAIN }, { name: 'check.hxml', source: HXML }]
		);
		final ok: OracleConfig = { hxml: 'check.hxml', dir: dir, defines: ['ok'] };
		final bad: OracleConfig = { hxml: 'check.hxml', dir: dir, defines: ['bad'] };
		final confirmed: OracleDecision = CompilerOracle.typecheckDeciding([ok]);
		Assert.isTrue(confirmed.outcome.match(Confirmed), Std.string(confirmed.outcome));
		Assert.isNull(confirmed.decidedBy, 'a confirmation names no configuration');
		final rejected: OracleDecision = CompilerOracle.typecheckDeciding([ok, bad]);
		Assert.isTrue(rejected.outcome.match(Rejected(_)), Std.string(rejected.outcome));
		Assert.equals(bad, rejected.decidedBy);
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A first configuration that cannot run decides at once: no configuration behind it is compiled. */
	public function testAnUnavailableFirstConfigurationDecidesWithoutACompile(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir(
			'oracledeciding', [{ name: 'Main.hx', source: MAIN }, { name: 'check.hxml', source: HXML }]
		);
		final gone: OracleConfig = {
			hxml: 'check.hxml',
			dir: dir,
			defines: ['ok'],
			unavailable: 'generation failed'
		};
		final bad: OracleConfig = { hxml: 'check.hxml', dir: dir, defines: ['bad'] };
		final spent: Int = CompilerOracle.invocations;
		final decision: OracleDecision = CompilerOracle.typecheckDeciding([gone, bad]);
		Assert.isTrue(decision.outcome.match(Unavailable(_)), Std.string(decision.outcome));
		Assert.equals(gone, decision.decidedBy);
		Assert.equals(0, CompilerOracle.invocations - spent, 'the configuration behind an unavailable one is never compiled');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	#if (sys || nodejs)
	private static function oracleWorks(): Bool {
		final dir: String = CliFixture.writeDir('oracledeciding', [
			{ name: 'Main.hx', source: 'class Main {\n\tstatic function main() {}\n}\n' },
			{ name: 'check.hxml', source: HXML }
		]);
		final ok: Bool = CompilerOracle.typecheck('check.hxml', dir).match(Confirmed);
		CliFixture.removeDir(dir);
		return ok;
	}
	#end

}
