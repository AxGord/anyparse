package unit.devkit;

import anyparse.util.Compare;
import devkit.FixtureCache;
import js.node.Fs.Fs;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

/**
 * `FixtureCache` upkeep: the tally a run prints, and which store entries a prune takes — only the store's own kinds of
 * file, only past the age limit in WHOLE days, as `find -mtime +N` counts them. The shim itself needs a compiler and a
 * replay build, so it is proven against the shell twin by running both, not here.
 */
@:nullSafety(Strict) final class FixtureCacheTest extends Test {

	private static inline final DAY_MS: Float = 86400000;

	public function testTheTallyCountsEachOutcomeInSortedOrder(): Void {
		TempDir.with(dir -> {
			final file: String = dir.file('tally');
			File.saveContent(file, 'miss\nhit\nhit\npass\nhit\nmiss\n');
			Assert.equals('3 hit, 2 miss, 1 pass', FixtureCache.tally(file));
			File.saveContent(file, '');
			Assert.equals('', FixtureCache.tally(file), 'an empty tally says nothing');
			Assert.isNull(FixtureCache.tally(dir.file('none')), 'and a missing one says less');
		});
	}

	public function testAPruneTakesOnlyTheStoresOwnFilesPastTheLimit(): Void {
		TempDir.with(dir -> {
			final store: String = dir.file('store');
			FileSystem.createDirectory('$store/sub');
			final now: Float = Date.now().getTime();
			// the store's kinds of file, then two it does not own
			final kinds: Array<String -> String> = [
				age -> '$age.json.gz',
				age -> 'fixture-cache-$age.js',
				age -> 'build-$age.log',
				age -> '$age.tmp',
				age -> '$age.txt',
				age -> 'other-$age.js'
			];
			for (kind in kinds) {
				aged('$store/${kind('old')}', now - 9 * DAY_MS);
				// eight days less an hour is seven WHOLE days: not past a seven-day limit
				aged('$store/${kind('edge')}', now - 8 * DAY_MS + DAY_MS / 24);
				aged('$store/${kind('new')}', now);
			}
			aged('$store/sub/old.json.gz', now - 9 * DAY_MS);
			FixtureCache.prune(store, 7);
			final left: Array<String> = FileSystem.readDirectory(store);
			left.sort(Compare.compareString);
			final expected: Array<String> = ['sub', 'old.txt', 'other-old.js'];
			for (kind in kinds) for (age in ['edge', 'new']) expected.push(kind(age));
			expected.sort(Compare.compareString);
			Assert.same(expected, left);
			Assert.isTrue(FileSystem.exists('$store/sub/old.json.gz'), 'a prune never descends');
		});
	}

	/** The shim's stamp names the compiler a link leads to, so another install behind the same link is another compiler. */
	@:pin('control')
	@:killer('M-FIXTURE-CACHE-HAXE-LINK-UNRESOLVED')
	public function testTheCompilerIsTheFileALinkOnPathLeadsTo(): Void {
		if (js.Node.process.platform == 'win32') {
			Assert.isNull(FixtureCache.realHaxe());
			return;
		}
		TempDir.with(dir -> {
			File.saveContent(dir.file('compiler'), '');
			Fs.chmodSync(dir.file('compiler'), '755');
			FileSystem.createDirectory(dir.file('bin'));
			Fs.symlinkSync(dir.file('compiler'), dir.file('bin/haxe'));
			final path: Null<String> = Sys.getEnv('PATH');
			Sys.putEnv('PATH', dir.file('bin'));
			CliFixture.always(
				() -> Sys.putEnv('PATH', path), () -> Assert.equals(Fs.realpathSync(dir.file('compiler')), FixtureCache.realHaxe())
			);
		});
	}

	private static function aged(path: String, at: Float): Void {
		File.saveContent(path, 'x');
		final when: Date = Date.fromTime(at);
		Fs.utimesSync(path, when, when);
	}

}
