package unit.cli;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.query.Cli;

/** Scoped structure-field rename uses type evidence from the configured project context. */
@:nullSafety(Strict) class RenameTypedLiteralCliTest extends Test {

	private static final DECLARING: String = 'package p;\n\ntypedef Ctx = {\n\tfinal flag: Bool;\n}\n\nclass Build {}\n';

	@:pin('control')
	@:killer('M-RENAME-SCOPE-PROJECT-RESOLUTION')
	public function testAnnotatedFinalResolvesPastReadOnlyImport(): Void {
		#if (sys || nodejs)
		final dir: String = fixture(': Ctx');
		CliFixture.always(CliFixture.removeDir.bind(dir), () -> {
			Assert.equals(0, rename(dir));
			final declaring: String = File.getContent('$dir/src/p/Build.hx');
			final reader: String = File.getContent('$dir/src/p/Reader.hx');
			Assert.stringContains('final enabled: Bool;', declaring);
			Assert.stringContains('{enabled: true}', reader);
			Assert.stringContains('return {enabled: false};', reader);
			Assert.stringContains('accept({enabled: false});', reader);
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	@:pin('control')
	@:killer('M-LITERAL-FIELD-REFUSES')
	public function testUnannotatedFinalStillRefuses(): Void {
		#if (sys || nodejs)
		final dir: String = fixture('');
		CliFixture.always(CliFixture.removeDir.bind(dir), () -> {
			final before: String = File.getContent('$dir/src/p/Reader.hx');
			Assert.isTrue(rename(dir) != 0);
			Assert.equals(DECLARING, File.getContent('$dir/src/p/Build.hx'));
			Assert.equals(before, File.getContent('$dir/src/p/Reader.hx'));
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	#if (sys || nodejs)
	private static function fixture(binding: String): String {
		return CliFixture.writeTree('renametypedliteral', [
			{ name: 'apq.json', source: '{"resolutionRoots":["deps"],"resolutionStd":false}' },
			{ name: 'deps/support/Helper.hx', source: 'package support;\nclass Helper {}\n' },
			{ name: 'src/p/Build.hx', source: DECLARING },
			{
				name: 'src/p/Reader.hx',
				source: 'package p;\nimport p.Build.Ctx;\nimport support.Helper;\nclass Reader {\n'
				+ '\tstatic function make(): Ctx { return {flag: false}; }\n\tstatic function accept(value: Ctx): Void {}\n'
				+ '\tstatic function read(): Void {\n\t\tfinal value$binding = {flag: true};\n\t\taccept({flag: false});\n\t}\n}\n'
			}
		]);
	}

	private static function rename(dir: String): Int {
		return Cli.run([
			'rename',
			'$dir/src/p/Build.hx',
			'--select',
			'FinalField:flag',
			'enabled',
			'--scope',
			'$dir/src',
			'--write'
		]);
	}
	#end

}
