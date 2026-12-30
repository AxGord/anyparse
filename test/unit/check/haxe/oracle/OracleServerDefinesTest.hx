package unit.check.haxe.oracle;

import anyparse.check.haxe.oracle.OracleServerPool;
import anyparse.proc.ProcessRun;

/**
 * A warm compile applies its configuration's defines to every arm of the hxml, as a cold one does: code reached only under
 * `#if <define>` is typed, so an edit it rejects is red through the server. Each test compiles one tree through a real server
 * under two configurations of one hxml, one without the define (green) and one with it (red).
 */
final class OracleServerDefinesTest extends Test {

	private static final DEFINE: String = 'otm_gated';

	private static final GATED: String =
		'class Gated {\n\tstatic function main() {\n\t\t#if otm_gated\n\t\tfinal n: Int = "s";\n\t\ttrace(n);\n\t\t#end\n\t}\n}\n';

	private static final PLAIN: String = 'class Plain {\n\tstatic function main() {}\n}\n';
	private static final ONE_ARM: String = '-cp .\n-main Gated\n--no-output\n';
	private static final GATED_FIRST: String = '-cp .\n-main Gated\n--no-output\n--next\n-cp .\n-main Plain\n--no-output\n';
	private static final GATED_LAST: String = '-cp .\n-main Plain\n--no-output\n--next\n-cp .\n-main Gated\n--no-output\n';

	@:pin('control')
	@:killer('M-WARM-COMPILE-DROPS-DEFINES')
	public function testAWarmCompileOfOneArmAppliesTheDefine(): Void {
		assertGatedRed(ONE_ARM);
	}

	@:pin('control')
	@:killer('M-WARM-COMPILE-DROPS-DEFINES')
	public function testAWarmCompileAppliesTheDefineToTheFirstArm(): Void {
		assertGatedRed(GATED_FIRST);
	}

	@:pin('control')
	@:killer('M-WARM-COMPILE-DROPS-DEFINES')
	public function testAWarmCompileAppliesTheDefineToTheLastArm(): Void {
		assertGatedRed(GATED_LAST);
	}

	/** Compiles a tree whose build is `hxml` through warm servers, without and with the define: green, then red. */
	private static function assertGatedRed(hxml: String): Void {
		#if nodejs
		final root: String = CliFixture.writeTree('apq_defines', [
			{ name: 'build.hxml', source: hxml },
			{ name: 'Gated.hx', source: GATED },
			{ name: 'Plain.hx', source: PLAIN }
		]);
		final plain: OracleConfig = { hxml: 'build.hxml', dir: root, defines: [] };
		final gated: OracleConfig = { hxml: 'build.hxml', dir: root, defines: [DEFINE] };
		final pool: OracleServerPool = new OracleServerPool(() -> []);
		CliFixture.always(() -> {
			pool.stop();
			CliFixture.removeDir(root);
		}, () -> {
			pool.start([plain, gated]);
			Assert.isTrue(pool.running(), 'a server came up');
			final runs: Array<Null<ProcessRun>> = pool.compile([plain, gated]);
			Assert.equals(0, runs[0]?.status, 'the tree is green without the define');
			Assert.notNull(runs[1], 'a server answered the gated configuration');
			Assert.isTrue(runs[1] != null && runs[1]?.status != 0, 'the define reaches the gated code through the server');
		});
		#else
		Assert.pass('non-node target');
		#end
	}

}
