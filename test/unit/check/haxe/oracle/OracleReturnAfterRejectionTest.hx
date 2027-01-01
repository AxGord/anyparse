package unit.check.haxe.oracle;

#if nodejs
import sys.io.File;
#end
import anyparse.query.Cli;

using StringTools;

/**
 * A build the compiler rejected in another state of the checkout answers nothing for the state before it: back at the earlier
 * hxml with a table its macro refuses, a lint that would find the earlier green in a store of the oracle compiles instead.
 *
 * Each scenario is one way to meet the rejection and the store that would answer the lint that returns.
 */
@:nullSafety(Strict) final class OracleReturnAfterRejectionTest extends Test {

	private static final REPORT: Array<String> = ['lint'];
	private static final FIX: Array<String> = ['lint', '--fix'];

	#if nodejs
	private static final HXML: String = '-cp .\n-main Good\n-js bin/app.js\n--macro Refuse.run()\n';

	/** Refuses the build unless `table.txt` says `ok`, which no fingerprint of the sources sees. */
	private static final REFUSE: String = 'class Refuse {\n\tstatic function run() {\n\t\tif (sys.io.File.getContent("table.txt") != "ok") '
		+ 'haxe.macro.Context.fatalError("refused table", haxe.macro.Context.currentPos());\n\t}\n}\n';

	/** A number in the source, so that no answer an earlier run of the suite stored is found here. */
	private static final RUN: Int = Std.random(0x7fffffff);
	#end

	/** The green `-v` compile a report left for the next process (`OracleBaselineCache`). */
	@:pin('control')
	@:killer('M-RUNMEMO-RED-KEEPS-THE-BASELINE')
	public function testAReportAfterARejectingReport(): Void {
		returning('baseline', REPORT, REPORT, REPORT);
	}

	/** The same green compile, the rejection met by the command that records verdicts, which no run remembers. */
	@:pin('control')
	@:killer('M-ORACLE-REJECTED-VERDICT-DROPS-NOTHING')
	public function testAReportAfterARejectionTheOracleCommandRecorded(): Void {
		returning('recorded', REPORT, ['oracle'], REPORT);
	}

	/** The verdict a report stored (`OracleCache`): a `--fix` run stores none of its own. */
	@:pin('control')
	@:killer('M-RUNMEMO-RED-KEEPS-THE-VERDICT')
	public function testAReportAfterARejectingFixRun(): Void {
		returning('verdict', REPORT, FIX, REPORT);
	}

	/** The typecheck stored beside the facts of a `--fix` run (`TypedFactsCache`): a report that rejects compiles no facts. */
	@:pin('control')
	@:killer('M-RUNMEMO-RED-KEEPS-THE-FACTS')
	public function testAFixRunAfterARejectingReport(): Void {
		returning('facts', FIX, REPORT, FIX);
	}

	/**
	 * Ask a project named `word` for its verdict by the command `opening`, green, then by `away` under another hxml with a table its
	 * macro refuses, then by `back` under the first hxml with that table still there, which the compiler rejects.
	 */
	private static function returning(word: String, opening: Array<String>, away: Array<String>, back: Array<String>): Void {
		#if nodejs
		final source: String = 'class Good {\n\tpublic static inline function main():Void {\n\t\ttrace(\'$word $RUN\');\n\t}\n}\n';
		final dir: String = CliFixture.writeTree('oraclereturn', [
			{ name: 'Good.hx', source: source },
			{ name: 'Refuse.hx', source: REFUSE },
			{ name: 'check.hxml', source: HXML },
			{ name: 'apq.json', source: '{"compilerOracle":"check.hxml"}' },
			{ name: 'table.txt', source: 'ok' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(dir), () -> {
			if (!CompilerOracle.typecheck('check.hxml', dir).match(Confirmed)) {
				Assert.pass('haxe unavailable — skipped');
				return;
			}
			Assert.isFalse(refused(dir, opening), 'the table is accepted');
			File.saveContent('$dir/table.txt', 'bad');
			File.saveContent('$dir/check.hxml', '$HXML-D two\n');
			Assert.isTrue(refused(dir, away), 'another hxml is compiled, and the table refused');
			File.saveContent('$dir/check.hxml', HXML);
			Assert.isTrue(refused(dir, back), 'so is the first hxml, though it was green with the earlier table');
			Assert.equals(source, File.getContent('$dir/Good.hx'), 'no run edited the source, which would be another input');
		});
		#else
		Assert.pass('stderr capture needs the node target');
		#end
	}

	#if nodejs
	/** Whether `command` over the project in `dir` says its build was rejected. */
	private static function refused(dir: String, command: Array<String>): Bool {
		var out: String = '';
		final args: Array<String> = command.concat(['$dir/Good.hx']);
		final err: String = CliFixture.captureStderr(() -> out = CliFixture.captureStdout(Cli.run.bind(args)));
		return (out + err).contains('refused table');
	}
	#end

}
