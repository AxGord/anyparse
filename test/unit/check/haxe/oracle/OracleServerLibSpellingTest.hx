package unit.check.haxe.oracle;

import anyparse.check.haxe.oracle.OracleServerPool;
import anyparse.proc.ProcessRun;

/**
 * A file the compiler reaches through a `-lib` whose dev path spells a directory through a symlink is known to the warm
 * server under that spelling, not under its realpath, so the edit of such a file must be invalidated under both. A rewrite
 * inside the second the server compiled it is the case no modification time tells, which makes the miss deterministic.
 */
final class OracleServerLibSpellingTest extends Test {

	private static final LIB_A: String = 'package lib;\n\nclass A {\n\tpublic var x:Int = 1;\n\n\tpublic function new() {}\n}\n';
	private static final LIB_A_FINAL: String = 'package lib;\n\nclass A {\n\tpublic final x:Int = 1;\n\n\tpublic function new() {}\n}\n';

	@:pin('control')
	@:killer('M-POOL-INVALIDATES-EVERY-SPELLING')
	public function testAnEditOfAFileSeenThroughALibraryDevPathSpelledByALinkIsSeen(): Void {
		#if nodejs
		final root: String = CliFixture.writeTree('apq_libspelling', [
			{ name: 'real/src/Main.hx', source: 'class Main {\n\tstatic function main() {\n\t\tlib.B.poke(new lib.A());\n\t}\n}\n' },
			{ name: 'real/src/lib/A.hx', source: LIB_A },
			{
				name: 'real/src/lib/B.hx',
				source: 'package lib;\n\nclass B {\n\tpublic static function poke(a:A):Void {\n\t\ta.x = 2;\n\t}\n}\n'
			},
			{ name: 'real/build.hxml', source: '-lib mylib\n-main Main\n--no-output\n' },
			{ name: 'real/.haxelib/.repo-version', source: '1\n' },
			{ name: 'real/.haxelib/mylib/.dev', source: '' }
		]);
		js.node.Fs.symlinkSync('$root/real', '$root/link');
		sys.io.File.saveContent('$root/real/.haxelib/mylib/.dev', '$root/link/src/');
		final written: String = '$root/link/src/lib/A.hx';
		final config: OracleConfig = { hxml: 'build.hxml', dir: '$root/real', defines: [] };
		final pool: OracleServerPool = new OracleServerPool(() -> [written]);
		var after: Null<ProcessRun> = null;
		CliFixture.always(() -> {
			pool.stop();
			sys.FileSystem.deleteFile('$root/link');
			CliFixture.removeDir(root);
		}, () -> {
			pool.start([config]);
			Assert.isTrue(pool.running(), 'a server came up');
			Assert.equals(0, pool.compile([config])[0]?.status, 'the tree starts green');
			final stamp: Date = js.node.Fs.statSync(written).mtime;
			sys.io.File.saveContent(written, LIB_A_FINAL);
			js.node.Fs.utimesSync(written, stamp, stamp);
			after = pool.compile([config])[0];
		});
		Assert.notNull(after, 'a server answered');
		Assert.isTrue(after != null && after.status != 0, 'B writes the field, so the compiler refuses the final');
		#else
		Assert.pass('non-node target');
		#end
	}

}
