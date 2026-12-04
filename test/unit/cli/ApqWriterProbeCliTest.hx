package unit.cli;

#if (sys || nodejs)
import sys.FileSystem;
#end
import anyparse.query.Cli;

/**
 * End-to-end probe for `apq ast --writer-probe` (and `probe --writer-probe`) — emits trivia + plain
 * writer outputs side-by-side from a single CLI invocation. Replaces
 * the two-command dance (`hxq ast --writer-output` then
 * `--writer-output-plain`) when constructing a unit-test
 * `writerEquals` expected literal.
 *
 * Both pipelines run independently and only-both-success → exit 0; the fences, the
 * `.hxtest` section-1 options and the refusals are asserted on the output.
 */
@:nullSafety(Strict)
class ApqWriterProbeCliTest extends Test {

	public function testHelpReturnsOk(): Void {
		var code: Int = -1;
		final out: String = CliFixture.captureStdout(() -> code = Cli.run(['ast', '--help']));
		Assert.equals(0, code);
		Assert.stringContains('--writer-probe', out);
	}

	public function testSimpleClassSucceeds(): Void {
		#if (sys || nodejs)
		final input: String = CliFixture.write('apq_writer_probe', 'class C {}');
		Assert.equals(0, Cli.run(['ast', input, '--writer-probe']));
		FileSystem.deleteFile(input);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testTypedefAnonStructSucceeds(): Void {
		// The pipeline divergence target: trivia keeps layout, plain
		// flattens — both must succeed independently.
		#if (sys || nodejs)
		final input: String = CliFixture.write('apq_writer_probe', 'typedef T = {\n\tvar x:Int;\n}');
		Assert.equals(0, Cli.run(['ast', input, '--writer-probe']));
		FileSystem.deleteFile(input);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testUnparseableInputExitsRuntime(): Void {
		#if (sys || nodejs)
		final input: String = CliFixture.write('apq_writer_probe', 'class C {');
		Assert.equals(1, Cli.run(['ast', input, '--writer-probe']));
		FileSystem.deleteFile(input);
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testMissingFileExitsUsage(): Void {
		Assert.equals(2, Cli.run(['ast', '--writer-probe']));
	}

	public function testUnknownFlagExitsUsage(): Void {
		Assert.equals(2, Cli.run(['ast', '--writer-probe', '--bogus', 'foo.hx']));
	}

	public function testTwoFilesExitsUsage(): Void {
		Assert.equals(2, Cli.run(['ast', '--writer-probe', 'a.hx', 'b.hx']));
	}

	// -- `probe --writer-probe` inline-source variant --

	public function testProbeWriterProbeFlagSucceedsOnInlineCode(): Void {
		// `probe '<code>' --writer-probe` mirrors `ast <file> --writer-probe`
		// for inline source — no scratch file needed. Same exit
		// semantics: 0 iff both trivia + plain pipelines succeed.
		Assert.equals(0, Cli.run(['probe', 'class C {}', '--writer-probe']));
	}

	public function testProbeWriterProbeUnparseableInputExitsRuntime(): Void {
		// Mirrors `ast --writer-probe`'s unparseable-input contract.
		Assert.equals(1, Cli.run(['probe', 'class C {', '--writer-probe']));
	}

	/** Both writer outputs arrive, each under its own fence, trivia first. */
	@:pin('control')
	@:killer('M-AST-WRITER-PROBE-PLAIN-FENCE')
	public function testBothWriterOutputsArriveUnderTheirFences(): Void {
		#if nodejs
		final input: String = CliFixture.write('apq_writer_probe', 'class C {}');
		var code: Int = -1;
		final out: String = CliFixture.captureStdout(() -> code = Cli.run(['ast', input, '--writer-probe']));
		Assert.equals(0, code);
		final trivia: Int = out.indexOf('=== trivia ===\n');
		final plain: Int = out.indexOf('=== plain ===\n');
		Assert.isTrue(trivia >= 0 && plain > trivia, out);
		FileSystem.deleteFile(input);
		#else
		Assert.pass('non-nodejs target');
		#end
	}

	/** A `.hxtest` file's section-1 options drive the writer under `--writer-probe`, as they do under `--writer-output`. */
	@:pin('control')
	@:killer('M-AST-WRITER-PROBE-IGNORES-SECTION1')
	public function testHxtestSectionOneOptionsDriveTheProbe(): Void {
		#if nodejs
		final input: String = CliFixture.writeAs(
			'apq_writer_probe_h1', 'hxtest',
			'{"indentation": {"character": "    "}}\n---\n\nclass C { var x:Int = 0; }\n\n---\n\nclass C {\n    var x:Int = 0;\n}\n'
		);
		final out: String = CliFixture.captureStdout(() -> Cli.run(['ast', input, '--writer-probe']));
		Assert.stringContains('\n    var x:Int = 0;\n', out);
		FileSystem.deleteFile(input);
		#else
		Assert.pass('non-nodejs target');
		#end
	}

	/** `--writer-probe` prints both pipelines, so it cannot be combined with an option that picks one or diffs. */
	@:pin('control')
	@:killer('M-AST-WRITER-PROBE-COMBINES')
	public function testWriterProbeRefusesTheOptionsThatPickOnePipeline(): Void {
		for (other in ['--writer-output', '--writer-output-plain', '--diff', '--type-refs'])
			Assert.equals(2, Cli.run(['ast', '--code', 'class C {}', '--writer-probe', other]), other);
	}

}
