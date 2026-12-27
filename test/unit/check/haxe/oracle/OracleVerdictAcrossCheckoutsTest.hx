package unit.check.haxe.oracle;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.core.EnvFlag;
import anyparse.query.Cli;
import haxe.io.Path;

using StringTools;

/** What one lint of a checkout answered, and how many compiles it paid for the answer. */
private typedef LintedCheckout = { final exit: Int; final compiles: Int; final printed: String; }

/**
 * A verdict taken in one checkout answers a second checkout of the same content (`OracleCache`), and nothing that could
 * change the answer is left out of what the two are compared by.
 *
 * Each scenario writes the same files into two directories and counts the compiles the second lint paid. No two scenarios
 * share a source text: the reuse under test would otherwise carry a verdict from one into the other.
 */
@:nullSafety(Strict) final class OracleVerdictAcrossCheckoutsTest extends Test {

	#if (sys || nodejs)
	private static final HXML: String = '-cp .\n-main Good\n';
	private static final CONFIG: String = '{"compilerOracle":"check.hxml"}';

	/** A number in every source text, so that no verdict an earlier run of the suite stored answers a first lint here. */
	private static final RUN: Int = Std.random(0x7fffffff);
	#end

	/** A second checkout of the content a first one was typechecked with asks the compiler nothing and finds the same. */
	@:killer('M-ORACLE-MANIFEST-ABSOLUTE')
	@:pin('control')
	public function testASecondCheckoutReusesTheVerdict(): Void {
		#if (sys || nodejs)
		final files: Array<{ name: String, source: String }> = project('reused');
		final first: String = checkout(files);
		final second: String = checkout(files);
		final cold: LintedCheckout = lint(first);
		if (skipped(cold, first, second)) return;
		final warm: LintedCheckout = lint(second);
		Assert.equals(0, warm.compiles, 'the same content is not typechecked again');
		Assert.equals(cold.exit, warm.exit);
		Assert.equals(cold.printed.replace(first, ''), warm.printed.replace(second, ''), 'and the findings are the same');
		drop([first, second]);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** One changed byte of a source, of the hxml, or of a file a macro may read is another compile input in any checkout. */
	@:killer('M-ORACLE-VERDICT-DATA-UNSEEN')
	@:pin('control')
	public function testAChangedCheckoutIsCompiled(): Void {
		#if (sys || nodejs)
		final files: Array<{ name: String, source: String }> = project('changed').concat([{ name: 'table.json', source: '[1]' }]);
		final first: String = checkout(files);
		final changes: Array<{ name: String, source: String }> = [
			{ name: 'Good.hx', source: main('changee') },
			{ name: 'check.hxml', source: '$HXML-D other\n' },
			{ name: 'table.json', source: '[2]' }
		];
		if (skipped(lint(first), first, first)) return;
		for (change in changes) {
			final second: String = checkout(files);
			File.saveContent('$second/${change.name}', change.source);
			Assert.isTrue(lint(second).compiles > 0, 'a changed ${change.name} is typechecked');
			drop([second]);
		}
		drop([first]);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The library a project resolves is part of the input: another version of the same sources is typechecked, the same one is not. */
	@:killer('M-ORACLE-MANIFEST-ABSOLUTE')
	@:pin('control')
	public function testAnotherLibraryVersionIsCompiled(): Void {
		#if (sys || nodejs)
		final first: String = checkout(withLibrary('1.0.0'));
		final same: String = checkout(withLibrary('1.0.0'));
		final other: String = checkout(withLibrary('2.0.0'));
		if (!skipped(lint(first), first, same)) {
			Assert.equals(0, lint(same).compiles, 'the same version is not typechecked again');
			Assert.isTrue(lint(other).compiles > 0, 'another version is');
			drop([first, same]);
		}
		drop([other]);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A rejection naming a file by its absolute path is given back with the path of the checkout that asks. */
	@:killer('M-ORACLE-VERDICT-FOREIGN-PATH')
	@:pin('control')
	public function testARejectionNamesTheAskingCheckout(): Void {
		#if (sys || nodejs)
		final files: Array<{ name: String, source: String }> = [
			{ name: 'Good.hx', source: main('rejected') },
			{
				name: 'Refuse.hx',
				source: 'class Refuse {\n\tstatic function run() {\n\t\thaxe.macro.Context.fatalError("no table in " + Sys.getCwd() '
					+ '+ "table.json", haxe.macro.Context.currentPos());\n\t}\n}\n'
			},
			{ name: 'check.hxml', source: '$HXML--macro Refuse.run()\n' },
			{ name: 'apq.json', source: CONFIG }
		];
		final first: String = checkout(files);
		final second: String = checkout(files);
		final cold: LintedCheckout = lint(first);
		if (cold.compiles == 0 || !cold.printed.contains('no table in')) {
			Assert.pass('haxe unavailable or the cache declined — skipped');
		} else {
			final warm: LintedCheckout = lint(second);
			Assert.equals(0, warm.compiles, 'the rejection is not compiled again');
			Assert.equals(cold.exit, warm.exit);
			Assert.isTrue(warm.printed.contains('${Path.withoutDirectory(second)}/table.json'), 'it names the checkout that asked');
			Assert.isFalse(warm.printed.contains(Path.withoutDirectory(first)), 'and not the one that compiled');
		}
		drop([first, second]);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A checkout back at an earlier hxml, a table its macro reads changed meanwhile, is typechecked again: neither the green nor the
	 * rejection of the earlier table answers, for the last verdict it had was of another hxml.
	 */
	@:killer('M-ORACLE-SLOTS-FIRST-NOTE-STANDS')
	@:pin('control')
	public function testAReturnToAnEarlierInputIsCompiledWhenATableChanged(): Void {
		#if (sys || nodejs)
		for (tables in [['ok', 'bad'], ['bad', 'ok']]) {
			final dir: String = checkout(reading('returned ${tables[0]}', tables[0]));
			final first: LintedCheckout = lint(dir);
			if (first.compiles == 0) {
				Assert.pass('haxe unavailable or the cache declined — skipped');
				drop([dir]);
				return;
			}
			Assert.equals(tables[0] == 'bad', refused(first));
			final hxml: String = File.getContent('$dir/check.hxml');
			File.saveContent('$dir/check.hxml', '$hxml-D two\n');
			File.saveContent('$dir/table.txt', 'ok');
			Assert.isTrue(lint(dir).compiles > 0, 'another hxml is typechecked');
			File.saveContent('$dir/check.hxml', hxml);
			File.saveContent('$dir/table.txt', tables[1]);
			final back: LintedCheckout = lint(dir);
			Assert.isTrue(back.compiles > 0, 'the earlier hxml with the table ${tables[1]} is typechecked');
			Assert.equals(tables[1] == 'bad', refused(back));
			drop([dir]);
		}
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A verdict read from another checkout is the last one of the checkout that read it: its own earlier one answers no changed table. */
	@:killer('M-ORACLE-SLOTS-HIT-NOT-LAST')
	@:killer('M-ORACLE-SLOTS-HIT-KEEPS-THE-BASELINE')
	@:pin('control')
	public function testAVerdictReadFromAnotherCheckoutIsTheLastOne(): Void {
		#if (sys || nodejs)
		final files: Array<{ name: String, source: String }> = reading('elsewhere', 'ok');
		final first: String = checkout(files);
		final second: String = checkout(files);
		final hxml: String = File.getContent('$first/check.hxml');
		File.saveContent('$second/check.hxml', '$hxml-D two\n');
		if (skipped(lint(first), first, second)) return;
		Assert.isTrue(lint(second).compiles > 0);
		File.saveContent('$first/check.hxml', '$hxml-D two\n');
		Assert.equals(0, lint(first).compiles, 'the other checkout answers');
		File.saveContent('$first/check.hxml', hxml);
		File.saveContent('$first/table.txt', 'bad');
		final back: LintedCheckout = lint(first);
		Assert.isTrue(back.compiles > 0);
		Assert.isTrue(refused(back));
		drop([first, second]);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A table git ignores tells two checkouts apart as well: the one that holds another text of it is typechecked. */
	@:killer('M-ORACLE-DATA-IGNORED-UNSEEN')
	@:pin('control')
	public function testAnotherIgnoredTableIsCompiled(): Void {
		#if (sys || nodejs)
		final first: String = tracked(reading('ignored', 'ok'));
		final second: String = tracked(reading('ignored', 'bad'));
		if (skipped(lint(first), first, second)) return;
		final other: LintedCheckout = lint(second);
		Assert.isTrue(other.compiles > 0);
		Assert.isTrue(refused(other));
		drop([first, second]);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** What builds left in a checkout, beside the output its hxml declares and in the compiler's `dump`, is no input of it. */
	@:killer('M-ORACLE-DATA-OUTPUTS-COUNT')
	@:killer('M-ORACLE-DATA-DUMP-COUNTS')
	@:pin('control')
	public function testACheckoutThatDiffersInItsOutputsReusesTheVerdict(): Void {
		#if (sys || nodejs)
		final files: Array<{ name: String, source: String }> = reading('built', 'ok');
		final first: String = tracked(files);
		final second: String = tracked(files);
		for (made in ['bin/app.js', 'bin/app.js.cache', 'dump/decoding_error.txt']) {
			sys.FileSystem.createDirectory(Path.directory('$second/$made'));
			File.saveContent('$second/$made', 'made');
		}
		if (skipped(lint(first), first, second)) return;
		Assert.equals(0, lint(second).compiles);
		drop([first, second]);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A project whose macro reads `table.txt`, holding `table`, and refuses the build unless it says `ok`. */
	private static function reading(word: String, table: String): Array<{ name: String, source: String }> {
		return [
			{ name: 'Good.hx', source: main(word) },
			{
				name: 'Refuse.hx',
				source: 'class Refuse {\n\tstatic function run() {\n\t\tif (sys.io.File.getContent("table.txt") != "ok") '
					+ 'haxe.macro.Context.fatalError("refused table", haxe.macro.Context.currentPos());\n\t}\n}\n'
			},
			{ name: 'check.hxml', source: '$HXML-js bin/app.js\n--macro Refuse.run()\n' },
			{ name: 'apq.json', source: CONFIG },
			{ name: 'table.txt', source: table }
		];
	}

	/** `checkout` in a git tree that ignores the table and what the builds make. */
	private static function tracked(files: Array<{ name: String, source: String }>): String {
		final dir: String = checkout(files.concat([{ name: '.gitignore', source: 'table.txt\nbin/\ndump/\n' }]));
		CliFixture.git(dir, ['init', '-q']);
		CliFixture.git(dir, ['add', '-A']);
		return dir;
	}

	private static function refused(linted: LintedCheckout): Bool {
		return linted.printed.contains('refused table');
	}

	#if (sys || nodejs)
	private static function main(word: String): String {
		return 'class Good {\n\tstatic function main() {\n\t\ttrace("$word $RUN");\n\t}\n}\n';
	}

	private static function project(word: String): Array<{ name: String, source: String }> {
		return [
			{ name: 'Good.hx', source: main(word) },
			{ name: 'check.hxml', source: HXML },
			{ name: 'apq.json', source: CONFIG }
		];
	}

	/** A project with its own library repository holding `shelf` at `version`, whose sources are the same at every version. */
	private static function withLibrary(version: String): Array<{ name: String, source: String }> {
		final held: String = '.haxelib/shelf/${version.replace('.', ',')}';
		return [
			{ name: 'Good.hx', source: 'class Good {\n\tstatic function main() {\n\t\ttrace(Shelf.NAME + $RUN);\n\t}\n}\n' },
			{ name: 'check.hxml', source: '$HXML-lib shelf\n' },
			{ name: 'apq.json', source: CONFIG },
			{ name: '.haxelib/shelf/.current', source: version },
			{ name: '$held/Shelf.hx', source: 'class Shelf {\n\tpublic static final NAME:String = "shelf";\n}\n' },
			{
				name: '$held/haxelib.json',
				source: '{"name":"shelf","version":"$version","license":"MIT","releasenote":"-","contributors":["a"]}'
			}
		];
	}

	private static function checkout(files: Array<{ name: String, source: String }>): String {
		return CliFixture.writeTree('oracleacross', files);
	}

	private static function drop(dirs: Array<String>): Void {
		for (dir in dirs) CliFixture.removeDir(dir);
	}

	private static function lint(dir: String): LintedCheckout {
		final before: Int = CompilerOracle.invocations;
		var exit: Int = -1;
		var out: String = '';
		final err: String = CliFixture.captureStderr(() -> out = CliFixture.captureStdout(() -> exit = Cli.run(['lint', '$dir/Good.hx'])));
		return { exit: exit, compiles: CompilerOracle.invocations - before, printed: out + (exit == 0 ? '' : err) };
	}

	/**
	 * Whether the first lint `cold` took no verdict to reuse — no compiler,
	 * or a cache declined — with the skip reported and the fixtures gone.
	 */
	private static function skipped(cold: LintedCheckout, first: String, second: String): Bool {
		if (cold.exit == 0 && cold.compiles > 0 && !EnvFlag.isSet('APQ_NO_ORACLE_CACHE')) return false;
		Assert.pass('haxe unavailable or the cache declined — skipped');
		drop([first, second]);
		return true;
	}
	#end

}
