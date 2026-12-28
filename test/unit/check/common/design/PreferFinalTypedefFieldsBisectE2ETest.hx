package unit.check.common.design;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.query.Cli;
import anyparse.query.OracleProvider.OracleOutcome;
import unit.cli.CliFixture;

/**
 * `prefer-final-typedef-fields` over a file holding several short typedefs, one of which the compiler rejects as final: the
 * bisect takes or leaves each typedef whole, so the others become final and the rejected one keeps its text.
 */
class PreferFinalTypedefFieldsBisectE2ETest extends Test {

	#if (sys || nodejs)
	private static final HXML: String = '-cp .\n-main Main\n--interp\n';
	private static inline final APQ: String = '{"compilerOracle":[{"hxml":"check.hxml"}],"resolutionRoots":["."]}';
	private static inline final CLEAN: String = 'typedef Clean = {a:Int, b:Int, ?c:() -> Void};';
	private static inline final PT: String = 'typedef Pt = {x:Int, y:Int};';
	private static inline final BOX: String = 'typedef Box = {w:Int, ?label:String};';
	private static final MAIN: String = 'import Ts.Box;\nimport Ts.Clean;\nimport Ts.Pt;\n\nclass Main {\n\tstatic function main() {\n'
		+ '\t\tfinal pt:Pt = {x: 1, y: 2};\n\t\tfinal holder:{x:Int} = pt;\n\t\tfinal box:Box = {w: 3};\n'
		+ '\t\tfinal clean:Clean = {a: 1, b: 2};\n\t\tSys.println(holder.x + box.w + clean.a);\n\t}\n}\n';
	#end

	@:pin('control')
	@:killer('M-PFTF-SPLIT-BODY')
	public function testTheTypedefsBesideTheOneTheCompilerRejectsBecomeFinal(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree('pftf-bisect', [
			{ name: 'Ts.hx', source: 'package;\n\n$CLEAN\n\n$PT\n\n$BOX\n' },
			{ name: 'Main.hx', source: MAIN },
			{ name: 'check.hxml', source: HXML },
			{ name: 'apq.json', source: APQ }
		]);
		if (!CompilerOracle.typecheck('check.hxml', dir).match(Confirmed)) {
			CliFixture.removeDir(dir);
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final log: String = CliFixture.captureStderr(() -> Cli.run(['lint', '--fix', '--rule', 'prefer-final-typedef-fields', dir]));
		final text: String = File.getContent('$dir/Ts.hx');
		Assert.isTrue(text.contains(PT), 'the typedef the compiler rejects as final keeps its text: $text');
		Assert.isTrue(text.contains('final a:Int;') && text.contains('final ?c:() -> Void;'), '$text\n$log');
		Assert.isTrue(text.contains('final w:Int;') && text.contains('final ?label:String;'), '$text\n$log');
		Assert.isTrue(CompilerOracle.typecheck('check.hxml', dir).match(Confirmed), 'the program still builds');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

}
