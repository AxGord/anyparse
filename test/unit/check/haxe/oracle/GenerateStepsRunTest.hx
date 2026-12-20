package unit.check.haxe.oracle;

#if (sys || nodejs)
import sys.FileSystem;
import sys.io.File;
#end
import anyparse.check.LintConfig;
import anyparse.check.config.GenerateFile;
import anyparse.check.config.GenerateNeed;
import anyparse.check.config.GenerateSteps;
import anyparse.check.config.GenerateStepsWriter;
import anyparse.check.haxe.oracle.GenerateStepsRun;
import anyparse.check.haxe.oracle.GenerationRecord;
import anyparse.check.haxe.oracle.GenerationRecordParser;
import anyparse.check.haxe.oracle.GenerationRecordWriter;
import anyparse.check.haxe.oracle.OracleGeneration;
import anyparse.check.haxe.oracle.OracleGenerationLock;
import anyparse.core.ContentHash;
import anyparse.core.FileHash;
import anyparse.grammar.json.JsonFormat;
import anyparse.query.OracleProvider.OracleOutcome;
import anyparse.query.OracleProvider.PreparedOracles;
import haxe.io.Path;
import testkit.TestConfigs;

using Lambda;
using StringTools;

/**
 * A `compilerOracle` entry's declarative `generate` (`GenerateSteps`, run by `GenerateStepsRun` inside
 * `OracleGeneration`): its program starts with its arguments and no shell, `clean` empties a tree before it,
 * `keep` prunes that tree and `write` writes files after it, a declared hxml the program does not write is
 * missing rather than stale, and a host or prerequisite it lacks skips the configuration without running it.
 *
 * The program is this node binary running `FAKE`, which writes each path it is given and appends its
 * arguments to `runs.txt`, so "ran" and "did not run" are both observed.
 */
@:nullSafety(Strict) final class GenerateStepsRunTest extends Test {

	private static final MAIN: String = 'class Main {\n\n\tpublic static function main() {\n\t\ttrace(1);\n\t}\n\n}\n';

	/**
	 * Writes every path among its arguments (an hxml as a valid build), makes `@<link>=<target>` a symbolic link, deletes the
	 * tree `!<dir>` names, and appends the arguments to `runs.txt`.
	 */
	private static final FAKE: String = "const fs = require('fs'), p = require('path');"
		+ " for (const f of process.argv.slice(1)) { if (f.startsWith('@')) { const [l, t] = f.slice(1).split('=');"
		+ ' fs.mkdirSync(p.dirname(l), { recursive: true }); fs.symlinkSync(t, l); continue; } if (f.startsWith(\'!\')) {'
		+ ' fs.rmSync(f.slice(1), { recursive: true }); continue; } fs.mkdirSync(p.dirname(f), { recursive: true }); fs.writeFileSync(f, '
		+ "f.endsWith('.hxml') ? '-cp .\\n-main Main\\n' : 'x'); } fs.appendFileSync('runs.txt', process.argv.slice(1).join('|') + '\\n');";

	private static final HXML: String = 'out/macos/haxe/release.hxml';

	/** Why a pin whose fixture needs a POSIX host does not run on this one. */
	private static final NOT_POSIX: String = 'the fixture needs a POSIX shell and a ".." taken from a link\'s target';

	/** An argument a shell would read as two commands: the program must receive it as one string. */
	@:pin('control')
	@:killer('M-STEPS-RUN-THROUGH-A-SHELL')
	public function testTheProgramStartsWithItsArgumentsAndNoShell(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final ready: PreparedOracles = OracleGeneration.prepare([entry(dir, steps(program([HXML, 'x && y'])))]);
		Assert.isNull(ready.oracles[0].unavailable, 'the generation ran: ${ready.notes}');
		Assert.equals('$HXML|x && y', ran(dir), 'the argument arrived whole, never split by a shell');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * `clean` empties its tree before the program, and `keep` deletes what lies outside the kept directories after it —
	 * never what lies deeper under a kept one, and never a symbolic link nor what it points at.
	 */
	@:pin('control')
	@:killer('M-STEPS-CLEAN-KEEPS-OLD-FILES')
	@:killer('M-STEPS-KEEP-PRUNES-NOTHING')
	public function testCleanEmptiesTheTreeAndKeepPrunesIt(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		FileSystem.createDirectory('$dir/out/macos/haxe');
		File.saveContent('$dir/out/macos/haxe/left.txt', 'old');
		FileSystem.createDirectory('$dir/outside');
		File.saveContent('$dir/outside/theirs.txt', 'theirs');
		final declared: GenerateSteps = steps(program([
			HXML,
			'out/assets/big.bin',
			'out/macos/haxe/sub/deep.txt',
			'@out/link=$dir/outside'
		]));
		declared.clean = ['out'];
		declared.keep = ['haxe'];
		final ready: PreparedOracles = OracleGeneration.prepare([entry(dir, declared)]);
		Assert.isNull(ready.oracles[0].unavailable, 'the generation ran: ${ready.notes}');
		Assert.isFalse(FileSystem.exists('$dir/out/macos/haxe/left.txt'), 'what an earlier run left is gone, even under a kept directory');
		Assert.isFalse(FileSystem.exists('$dir/out/assets/big.bin'), 'a file outside every kept directory is pruned');
		Assert.isTrue(FileSystem.exists('$dir/$HXML'), 'the hxml under a kept directory stays');
		Assert.isTrue(FileSystem.exists('$dir/out/macos/haxe/sub/deep.txt'), 'so does a file deeper under it');
		Assert.isTrue(FileSystem.exists('$dir/out/link'), 'a symbolic link is not deleted');
		Assert.isTrue(FileSystem.exists('$dir/outside/theirs.txt'), 'nor followed');
		// the fixture remover follows a link to a directory, so the link goes first
		FileSystem.deleteFile('$dir/out/link');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A declared hxml only a `write` produces exists after the run, line for line. */
	@:pin('control')
	@:killer('M-STEPS-WRITE-WRITES-NOTHING')
	public function testWriteWritesItsLinesAfterTheProgram(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final declared: GenerateSteps = steps(program(['out/other.txt']));
		final file: GenerateFile = { path: HXML, lines: ['-cp .', '-main Main'] };
		declared.write = [file];
		final ready: PreparedOracles = OracleGeneration.prepare([entry(dir, declared)]);
		Assert.isNull(ready.oracles[0].unavailable, 'the written hxml is the configuration\'s: ${ready.notes}');
		Assert.equals('-cp .\n-main Main\n', File.getContent('$dir/$HXML'), 'one line per entry');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A program that writes another target's hxml (a build tool falling back to another target on this host) leaves the
	 * declared one missing — even when an earlier generation left one there — so the configuration is unavailable and
	 * the stale hxml never answers.
	 */
	@:pin('control')
	@:killer('M-STEPS-STALE-HXML-SURVIVES')
	public function testAnHxmlTheProgramDoesNotWriteIsUnavailableNeverStale(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		FileSystem.createDirectory('$dir/out/macos/haxe');
		File.saveContent('$dir/$HXML', '-cp .\n-main Main\n');
		final ready: PreparedOracles = OracleGeneration.prepare([entry(dir, steps(program(['out/neko/haxe/release.hxml'])))]);
		final reason: String = ready.oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('wrote no'), 'the missing hxml is the reason: $reason');
		final verdict: OracleOutcome = CompilerOracle.typecheckAll(ready.oracles);
		Assert.isTrue(verdict.match(Unavailable(_)), 'the stale hxml is not asked: $verdict');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A generation declared for another host is skipped with one line naming it, and its program never runs. */
	@:pin('control')
	@:killer('M-STEPS-ANY-HOST')
	public function testAnotherHostIsSkippedWithoutARun(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final other: String = GenerateStepsRun.host() == 'windows' ? 'linux' : 'windows';
		final declared: GenerateSteps = steps(program([HXML]));
		declared.hosts = [other];
		final ready: PreparedOracles = OracleGeneration.prepare([entry(dir, declared)]);
		Assert.equals('needs a $other host', ready.oracles[0].unavailable, 'unavailable, naming the host');
		Assert.isTrue(ready.notes.contains('skipped: $dir/$HXML needs a $other host'), 'one skipped line: ${ready.notes}');
		Assert.equals('', ran(dir), 'the program never ran');
		final here: GenerateSteps = steps(program([HXML]));
		here.hosts = [other, GenerateStepsRun.host()];
		Assert.isNull(OracleGeneration.prepare([entry(dir, here)]).oracles[0].unavailable, 'a list naming this host runs here');
		Assert.equals(HXML, ran(dir));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A prerequisite whose check fails skips the configuration, naming what it needs and the check; one that passes lets it run. */
	@:pin('control')
	@:killer('M-STEPS-NEEDS-IGNORED')
	public function testAMissingPrerequisiteIsSkippedWithoutARun(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final lacking: GenerateSteps = steps(program([HXML]));
		final failing: GenerateNeed = { what: 'lime setup android', run: [node(), '-e', 'process.exit(3)'] };
		lacking.needs = [failing];
		final skipped: PreparedOracles = OracleGeneration.prepare([entry(dir, lacking)]);
		final reason: String = skipped.oracles[0].unavailable ?? '';
		Assert.isTrue(reason.startsWith('needs lime setup android') && reason.contains('exited 3'), 'what and why: $reason');
		Assert.isTrue(skipped.notes.exists(n -> n.startsWith('skipped: $dir/$HXML needs lime setup android')), '${skipped.notes}');
		Assert.equals('', ran(dir), 'the program never ran');
		Assert.isNull(writer(entry(dir, lacking)), 'the skipped generation holds no lock');
		final absent: GenerateSteps = steps(program([HXML]));
		final missing: GenerateNeed = { what: 'a tool', run: ['no-such-program-of-this-suite'] };
		absent.needs = [missing];
		final launch: String = OracleGeneration.prepare([entry(dir, absent)]).oracles[0].unavailable ?? '';
		Assert.isTrue(
			launch.startsWith('needs a tool') && launch.contains('could not launch'), 'a check that cannot start is unmet: $launch'
		);
		final counted: GenerateNeed = {
			what: 'lime setup android',
			run: [node(), '-e', "require('fs').appendFileSync('checks.txt', 'c\\n')"]
		};
		final met: GenerateSteps = steps(program([HXML]));
		met.needs = [counted];
		final other: GenerateSteps = steps(program(['out/second/release.hxml']));
		other.needs = [counted];
		final second: OracleConfig = entry(dir, other);
		second.hxml = '$dir/out/second/release.hxml';
		final both: PreparedOracles = OracleGeneration.prepare([entry(dir, met), second]);
		Assert.isNull(both.oracles[0].unavailable, 'a met prerequisite lets it run: ${both.notes}');
		Assert.isNull(both.oracles[1].unavailable, '${both.notes}');
		Assert.equals('c', File.getContent('$dir/checks.txt').trim(), 'one check answers every generation that names it');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** Without `keep` nothing is pruned, and a `clean` directory that did not exist is made before the program. */
	@:pin('control')
	@:killer('M-STEPS-PRUNE-WITHOUT-KEEP')
	public function testCleanWithoutKeepPrunesNothing(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final declared: GenerateSteps = steps(program([HXML, 'out/assets/big.bin']));
		declared.clean = ['out', 'fresh'];
		final ready: PreparedOracles = OracleGeneration.prepare([entry(dir, declared)]);
		Assert.isNull(ready.oracles[0].unavailable, 'the generation ran: ${ready.notes}');
		Assert.isTrue(FileSystem.exists('$dir/out/assets/big.bin'), 'every file the program wrote stays');
		Assert.isTrue(FileSystem.isDirectory('$dir/fresh'), 'the clean directory exists, empty');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A program that fails is not followed by its `write`: the configuration is unavailable with the program's status. */
	@:pin('control')
	@:killer('M-STEPS-WRITE-AFTER-FAILURE')
	public function testAFailedProgramIsNotFollowedByItsWrites(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final declared: GenerateSteps = steps([node(), '-e', 'process.exit(4)']);
		final file: GenerateFile = { path: HXML, lines: ['-cp .', '-main Main'] };
		declared.write = [file];
		final reason: String = OracleGeneration.prepare([entry(dir, declared)]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('exited 4'), 'the status is the reason: $reason');
		Assert.isFalse(FileSystem.exists('$dir/$HXML'), 'nothing was written after the failure');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A `clean` directory that cannot be made leaves the configuration unavailable, its program never run and its lock released. */
	@:pin('control')
	@:killer('M-STEPS-UNCLEARED-RUNS')
	public function testATreeThatCannotBeClearedIsUnavailableWithoutARun(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		File.saveContent('$dir/blocker', 'a file where a directory is declared');
		final declared: GenerateSteps = steps(program([HXML]));
		declared.clean = ['blocker/out'];
		final config: OracleConfig = entry(dir, declared);
		final ready: PreparedOracles = OracleGeneration.prepare([config]);
		final reason: String = ready.oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('could not clear'), 'the reason: $reason');
		Assert.isTrue(
			ready.notes.exists(n -> n.startsWith('could NOT regenerate $dir/$HXML') && n.contains('could not clear')), '${ready.notes}'
		);
		Assert.equals('', ran(dir), 'the program never ran');
		Assert.isNull(writer(config), 'the lock is released');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A `write` that cannot be written leaves the configuration unavailable, naming why. */
	@:pin('control')
	@:killer('M-STEPS-WRITE-FAILURE-IGNORED')
	public function testAWriteThatFailsIsUnavailable(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		File.saveContent('$dir/blocker', 'a file where a directory is declared');
		final declared: GenerateSteps = steps(program([HXML]));
		final file: GenerateFile = { path: 'blocker/extra.hxml', lines: ['x'] };
		declared.write = [file];
		final reason: String = OracleGeneration.prepare([entry(dir, declared)]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('could not finish'), 'the reason: $reason');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A prerequisite gone after a generation was recorded skips the configuration on the next run although nothing it
	 * declares moved: no verdict, no regeneration, and the recorded generation left as it was for when the setup returns.
	 */
	@:pin('control')
	@:killer('M-STEPS-NEEDS-IGNORED')
	@:killer('M-STEPS-NEEDS-NOT-ASKED')
	public function testACurrentGenerationStillNeedsItsPrerequisites(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		File.saveContent('$dir/setup.txt', 'set up');
		final declared: GenerateSteps = steps(program([HXML]));
		final setup: GenerateNeed = {
			what: 'lime setup android',
			run: [node(), '-e', "process.exit(require('fs').existsSync('setup.txt') ? 0 : 1)"]
		};
		declared.needs = [setup];
		final cold: PreparedOracles = OracleGeneration.prepare([entry(dir, declared, [])]);
		Assert.isNull(cold.oracles[0].unavailable, 'the cold run generates: ${cold.notes}');
		FileSystem.deleteFile('$dir/setup.txt');
		final warm: PreparedOracles = OracleGeneration.prepare([entry(dir, declared, [])]);
		final reason: String = warm.oracles[0].unavailable ?? '';
		Assert.isTrue(reason.startsWith('needs lime setup android') && reason.contains('exited 1'), 'no verdict: $reason');
		Assert.isTrue(warm.notes.exists(n -> n.startsWith('skipped: $dir/$HXML needs lime setup android')), '${warm.notes}');
		Assert.equals(HXML, ran(dir), 'only the cold run generated');
		final group: GenerationGroup = OracleGeneration.groupsOf([entry(dir, declared, [])])[0];
		Assert.isNull(OracleGeneration.staleness(group, []), 'the recorded generation is untouched');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Checks answer apart unless their directory and arguments are the same list: one whose arguments a separator would
	 * join to another's text, one that differs only in its last argument, and one that only extends another each get their
	 * own answer, while one check named by two generations runs once.
	 */
	@:pin('control')
	@:killer('M-STEPS-NEEDS-JOINED')
	public function testDistinctChecksAnswerApartAndOneCheckRunsOnce(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final script: String =
			"require('fs').appendFileSync('checks.txt', 'c\\n'); process.exit(process.argv[process.argv.length - 1] === 'ok' ? 0 : 1)";
		final ok: GenerateNeed = { what: 'ok', run: [node(), '-e', script, 'ok'] };
		final no: GenerateNeed = { what: 'no', run: [node(), '-e', script, 'no'] };
		final longer: GenerateNeed = { what: 'longer', run: [node(), '-e', script, 'ok', 'more'] };
		final joined: GenerateNeed = { what: 'joined', run: [node(), '-e', script, 'ok\nok'] };
		final apart: GenerateNeed = { what: 'apart', run: [node(), '-e', script, 'ok', 'ok'] };
		final needs: Array<GenerateNeed> = [ok, no, longer, joined, apart, ok];
		final configs: Array<OracleConfig> = [ for (i => need in needs) {
			final declared: GenerateSteps = steps(program(['out/$i/release.hxml']));
			declared.needs = [need];
			final config: OracleConfig = entry(dir, declared);
			config.hxml = '$dir/out/$i/release.hxml';
			config;
		} ];
		final prepared: PreparedOracles = OracleGeneration.prepare(configs);
		final skipped: Array<Bool> = prepared.oracles.map(o -> o.unavailable != null);
		Assert.equals('false,true,true,true,false,false', skipped.join(','), 'each check answers for itself: ${prepared.notes}');
		Assert.equals(5, File.getContent('$dir/checks.txt').trim().split('\n').length, 'five distinct checks, each run once');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A `clean` path through a symbolic link refuses the run: what the link points at is never emptied, the program never runs. */
	@:pin('control')
	@:killer('M-STEPS-THROUGH-A-LINK')
	@:killer('M-STEPS-CLEAN-FOLLOWS-A-LINK')
	public function testACleanPathThroughALinkRefusesTheRun(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final outside: String = fixture();
		File.saveContent('$outside/theirs.txt', 'theirs');
		js.node.Fs.symlinkSync(outside, '$dir/out');
		final declared: GenerateSteps = steps(program([HXML]));
		declared.clean = ['out/macos'];
		final reason: String = OracleGeneration.prepare([entry(dir, declared)]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('symbolic link'), 'the reason: $reason');
		Assert.isTrue(FileSystem.exists('$outside/theirs.txt'), 'what the link points at is left alone');
		Assert.equals('', ran(dir), 'the program never ran');
		FileSystem.deleteFile('$dir/out');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A `write` path through a link the program made, and a `clean` directory pruned through a link, are refused after the run. */
	@:pin('control')
	@:killer('M-STEPS-THROUGH-A-LINK')
	@:killer('M-STEPS-FINISH-FOLLOWS-A-LINK')
	public function testAWriteOrPruneThroughALinkIsRefused(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final outside: String = fixture();
		final declared: GenerateSteps = steps(program([HXML, '@gen=$outside']));
		final file: GenerateFile = { path: 'gen/extra.hxml', lines: ['x'] };
		declared.write = [file];
		final reason: String = OracleGeneration.prepare([entry(dir, declared)]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('symbolic link'), 'the reason: $reason');
		Assert.isFalse(FileSystem.exists('$outside/extra.hxml'), 'nothing is written through the link');
		File.saveContent('$outside/theirs.txt', 'theirs');
		final pruned: GenerateSteps = steps([node()]);
		pruned.clean = ['gen'];
		pruned.keep = ['haxe'];
		final refused: String = GenerateStepsRun.after(pruned, dir) ?? '';
		Assert.isTrue(refused.contains('symbolic link'), 'the prune root itself is judged: $refused');
		Assert.isTrue(FileSystem.exists('$outside/theirs.txt'), 'nothing is pruned through the link');
		FileSystem.deleteFile('$dir/gen');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A directory standing at a declared hxml is never a build file: the configuration is unavailable and the program never runs. */
	@:pin('control')
	@:killer('M-STEPS-DIRECTORY-HXML-RUNS')
	public function testADirectoryAtTheHxmlIsUnavailableWithoutARun(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		FileSystem.createDirectory('$dir/$HXML');
		final reason: String = OracleGeneration.prepare([entry(dir, steps(program(['out/other.txt'])))]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('is a directory'), 'the reason: $reason');
		Assert.equals('', ran(dir), 'the program never ran');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A program that leaves a directory at a declared hxml wrote no hxml: the configuration is unavailable and nothing is recorded. */
	@:pin('control')
	@:killer('M-STEPS-DIRECTORY-COUNTS-AS-HXML')
	public function testADirectoryTheProgramLeavesAtTheHxmlIsNoGeneration(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final config: OracleConfig = entry(dir, steps(program(['$HXML/inside.txt'])), []);
		final reason: String = OracleGeneration.prepare([config]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('wrote no'), 'the reason: $reason');
		final group: GenerationGroup = OracleGeneration.groupsOf([config])[0];
		Assert.isFalse(FileSystem.exists(OracleGeneration.recordFile(group)), 'no generation is recorded');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A `clean` directory the program removed is no failure: the others are pruned and the hxml written elsewhere stands. */
	@:pin('control')
	@:killer('M-STEPS-PRUNE-A-MISSING-DIRECTORY')
	public function testACleanDirectoryTheProgramRemovedIsNoFailure(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final declared: GenerateSteps = steps(program([HXML, 'out/assets/big.bin', '!scratch']));
		declared.clean = ['out', 'scratch'];
		declared.keep = ['haxe'];
		final ready: PreparedOracles = OracleGeneration.prepare([entry(dir, declared)]);
		Assert.isNull(ready.oracles[0].unavailable, 'the generation stands: ${ready.notes}');
		Assert.isTrue(FileSystem.exists('$dir/$HXML'), 'the hxml under the other clean directory stays');
		Assert.isFalse(FileSystem.exists('$dir/out/assets/big.bin'), 'the other clean directory is still pruned');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A `write` path through a dangling link the program made is refused before anything is made where the link points. */
	@:pin('control')
	@:killer('M-STEPS-THROUGH-A-LINK')
	@:killer('M-STEPS-FINISH-FOLLOWS-A-LINK')
	public function testAWriteThroughADanglingLinkIsRefused(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final outside: String = fixture();
		final declared: GenerateSteps = steps(program([HXML, '@gen=$outside/absent']));
		final file: GenerateFile = { path: 'gen/sub/extra.hxml', lines: ['x'] };
		declared.write = [file];
		final reason: String = OracleGeneration.prepare([entry(dir, declared)]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('symbolic link'), 'the reason: $reason');
		Assert.isFalse(FileSystem.exists('$outside/absent'), 'nothing is made where the dangling link points');
		FileSystem.deleteFile('$dir/gen');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A declared hxml reached through a link is neither deleted before the run nor taken after it: the file the link
	 * points at stays, the program does not run, and a program that leaves its hxml as a link records no generation.
	 */
	@:pin('control')
	@:killer('M-STEPS-CLEAN-FOLLOWS-A-LINK')
	@:killer('M-STEPS-LINKED-HXML-TAKEN')
	public function testAnHxmlThroughALinkIsNeverDeletedNorTaken(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final outside: String = fixture();
		FileSystem.createDirectory('$outside/macos/haxe');
		File.saveContent('$outside/macos/haxe/release.hxml', '-cp .\n-main Main\n');
		js.node.Fs.symlinkSync(outside, '$dir/out');
		final before: String = OracleGeneration.prepare([entry(dir, steps(program([HXML])))]).oracles[0].unavailable ?? '';
		Assert.isTrue(before.contains('symbolic link'), 'the reason: $before');
		Assert.isTrue(FileSystem.exists('$outside/macos/haxe/release.hxml'), 'the file the link reaches is not deleted');
		Assert.equals('', ran(dir), 'the program never ran');
		FileSystem.deleteFile('$dir/out');
		File.saveContent('$outside/real.hxml', '-cp .\n-main Main\n');
		final config: OracleConfig = entry(dir, steps(program(['@$HXML=$outside/real.hxml'])), []);
		final after: String = OracleGeneration.prepare([config]).oracles[0].unavailable ?? '';
		Assert.isTrue(after.contains('may not take') && after.contains('symbolic link'), 'the reason: $after');
		Assert.isFalse(FileSystem.exists(OracleGeneration.recordFile(OracleGeneration.groupsOf([config])[0])), 'no generation is recorded');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A record that matches a directory standing at the declared hxml — one an earlier engine could write — never makes it
	 * current: the configuration is unavailable, nothing is compiled, and no generation stays recorded for it.
	 */
	@:pin('control')
	@:killer('M-STEPS-DIRECTORY-NEVER-CURRENT')
	public function testARecordOfADirectoryIsNeverCurrent(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final config: OracleConfig = entry(dir, steps(program([HXML])), []);
		Assert.isNull(OracleGeneration.prepare([config]).oracles[0].unavailable, 'the first generation stands');
		FileSystem.deleteFile('$dir/$HXML');
		FileSystem.createDirectory('$dir/$HXML');
		final path: String = OracleGeneration.recordFile(OracleGeneration.groupsOf([config])[0]);
		final legacy: GenerationRecord = GenerationRecordParser.parse(File.getContent(path));
		final emptyDirectory: FileHash = { path: '$dir/$HXML', hash: ContentHash.md5('dir\n') };
		legacy.outputs = [emptyDirectory];
		File.saveContent(path, GenerationRecordWriter.write(legacy, JsonFormat.instance.compactWriteOptions));
		final reason: String = OracleGeneration.prepare([config]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('is a directory'), 'no verdict: $reason');
		Assert.equals(HXML, ran(dir), 'the program never ran again');
		Assert.isFalse(FileSystem.exists(path), 'no generation stays recorded for the directory');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A recorded hxml since replaced by a link to the same content is never current: the run is refused and the link's target kept. */
	@:pin('control')
	@:killer('M-STEPS-LINKED-HXML-CURRENT')
	public function testALinkedHxmlIsNeverCurrent(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final outside: String = fixture();
		final config: OracleConfig = entry(dir, steps(program([HXML])), []);
		Assert.isNull(OracleGeneration.prepare([config]).oracles[0].unavailable, 'the first generation stands');
		File.saveContent('$outside/release.hxml', File.getContent('$dir/$HXML'));
		FileSystem.deleteFile('$dir/$HXML');
		js.node.Fs.symlinkSync('$outside/release.hxml', '$dir/$HXML');
		final why: String = OracleGeneration.staleness(OracleGeneration.groupsOf([config])[0], []) ?? '';
		Assert.isTrue(why.contains('symbolic link'), 'the link itself is why it is stale: $why');
		final reason: String = OracleGeneration.prepare([config]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('symbolic link'), 'no verdict: $reason');
		Assert.isTrue(FileSystem.exists('$outside/release.hxml'), 'the link\'s target is kept');
		FileSystem.deleteFile('$dir/$HXML');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A slow prerequisite check spends none of the lock wait: a current generation whose lock another live run holds a
	 * little past the wait, counted from before the check, still waits it out and typechecks.
	 */
	@:pin('control')
	@:killer('M-STEPS-CHECKS-SPEND-THE-LOCK-WAIT')
	public function testASlowCheckSpendsNoLockWait(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final declared: GenerateSteps = steps(program([HXML]));
		final slow: GenerateNeed = { what: 'a slow check', run: [node(), '-e', 'setTimeout(() => {}, 2000)'] };
		declared.needs = [slow];
		final config: OracleConfig = entry(dir, declared, []);
		Assert.isNull(OracleGeneration.prepare([config]).oracles[0].unavailable, 'the first generation stands');
		final lock: String = OracleGeneration.lockDir(OracleGeneration.groupsOf([config])[0]);
		// the holder is no child of this process: a child that exits stays a zombie, alive to a signal, until this blocked process reaps it
		final launch: String = "const c = require('child_process').spawn(process.execPath, ['-e', 'setTimeout(() => {}, 4000)'],"
			+ " { detached: true, stdio: 'ignore' }); c.unref(); console.log(c.pid);";
		final other: Int = Std.parseInt(Std.string(js.node.ChildProcess.execFileSync(node(), ['-e', launch], { encoding: 'utf8' })).trim())
			?? 0;
		FileSystem.createDirectory('$lock/writer');
		File.saveContent('$lock/writer/owner', '$other\n${OracleGenerationLock.startTime(other)}\n${Date.now().getTime()}');
		final ready: PreparedOracles = OracleGeneration.prepare([config], 3000);
		Assert.isNull(ready.oracles[0].unavailable, 'the hold was waited out: ${ready.notes}');

		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A declared hxml outside the config's directory is judged by itself alone, never by the directories above it: a
	 * link the host keeps there (a temp directory under a linked system path) refuses nothing.
	 */
	@:pin('control')
	@:killer('M-STEPS-LINK-ABOVE-THE-ROOT')
	public function testAnHxmlOutsideTheRootIsJudgedByItselfAlone(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final outside: String = fixture();
		final real: String = fixture();
		js.node.Fs.symlinkSync(real, '$outside/linked');
		final config: OracleConfig = entry(dir, steps(program(['$outside/linked/macos/release.hxml'])));
		config.hxml = '$outside/linked/macos/release.hxml';
		final ready: PreparedOracles = OracleGeneration.prepare([config]);
		Assert.isNull(ready.oracles[0].unavailable, 'the link above it is not judged: ${ready.notes}');
		Assert.isTrue(FileSystem.exists('$real/macos/release.hxml'), 'the generation wrote it through that link');
		FileSystem.deleteFile('$outside/linked');
		CliFixture.removeDir(real);
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * The link guard is the declarative form's: a command line that writes its hxml under a linked directory is taken,
	 * recorded and current on the next run, as before the object form existed.
	 */
	@:pin('control')
	@:killer('M-STEPS-LINK-GUARD-ON-A-COMMAND-LINE')
	public function testACommandLineMayWriteThroughALink(): Void {
		#if (sys || nodejs)
		if (!posix()) {
			Assert.pass(NOT_POSIX);
			return;
		}
		final dir: String = fixture();
		final outside: String = fixture();
		js.node.Fs.symlinkSync(outside, '$dir/out');
		final config: OracleConfig = {
			hxml: '$dir/out/gen.hxml',
			dir: dir,
			defines: [],
			generate: {
				command: "printf '%s\\n' '-cp .' '-main Main' > out/gen.hxml && echo run >> runs.txt",
				root: dir,
				inputs: [],
				probeDir: false
			}
		};
		final first: PreparedOracles = OracleGeneration.prepare([config]);
		Assert.isNull(first.oracles[0].unavailable, 'the command\'s hxml is taken: ${first.notes}');
		final second: PreparedOracles = OracleGeneration.prepare([config]);
		Assert.isNull(second.oracles[0].unavailable, '${second.notes}');
		Assert.equals('run', ran(dir), 'the recorded generation stays current');
		FileSystem.deleteFile('$dir/out');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * An absolute hxml below the config directory, spelled with another letter case on a volume that folds case, is still
	 * below it: every component under the root is judged, so a linked one is refused rather than followed.
	 */
	@:pin('control')
	@:killer('M-STEPS-ROOT-BY-SPELLING')
	public function testAnHxmlBelowTheRootInAnotherCaseIsJudgedInside(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final spelled: String = dir.toUpperCase();
		if (spelled == dir || !FileSystem.exists(spelled)) {
			CliFixture.removeDir(dir);
			Assert.pass('a case-sensitive volume has one spelling of the root');
			return;
		}
		final outside: String = fixture();
		FileSystem.createDirectory('$outside/macos/haxe');
		File.saveContent('$outside/macos/haxe/release.hxml', '-cp .\n-main Main\n');
		js.node.Fs.symlinkSync(outside, '$dir/out');
		final config: OracleConfig = entry(dir, steps(program([HXML])));
		config.hxml = '$spelled/$HXML';
		final reason: String = OracleGeneration.prepare([config]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('symbolic link'), 'the reason: $reason');
		Assert.isTrue(FileSystem.exists('$outside/macos/haxe/release.hxml'), 'the file the link reaches is not deleted');
		Assert.equals('', ran(dir), 'the program never ran');
		FileSystem.deleteFile('$dir/out');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A config directory named through a link is still the root: what lies below it is judged, so a linked component is
	 * refused rather than the root passed over as a link and the path taken for one outside it.
	 */
	@:pin('control')
	@:killer('M-STEPS-ONLY-THE-LEAF-JUDGED')
	public function testARootNamedThroughALinkStillJudgesWhatIsBelowIt(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final outside: String = fixture();
		js.node.Fs.symlinkSync(dir, '$outside/root');
		js.node.Fs.symlinkSync(outside, '$dir/out');
		final reason: String = GenerateStepsRun.throughLink('$outside/root', ['out/macos/release.hxml']) ?? '';
		Assert.isTrue(reason.contains('symbolic link') && reason.contains('root/out '), 'the reason: $reason');
		FileSystem.deleteFile('$dir/out');
		FileSystem.deleteFile('$outside/root');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A link that leads to the config directory is a link, not the root, below that directory and outside it: a path through
	 * the one or ending at the other is refused.
	 */
	@:pin('control')
	@:killer('M-STEPS-LINK-BACK-TO-THE-ROOT')
	public function testALinkBackToTheRootIsStillALink(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		js.node.Fs.symlinkSync(dir, '$dir/self');
		final reason: String = GenerateStepsRun.throughLink(dir, ['self/gen']) ?? '';
		Assert.isTrue(reason.contains('symbolic link') && reason.contains('/self '), 'the reason: $reason');
		final outside: String = fixture();
		js.node.Fs.symlinkSync(dir, '$outside/alias');
		final alias: String = GenerateStepsRun.throughLink(dir, ['$outside/alias']) ?? '';
		Assert.isTrue(alias.contains('symbolic link $outside/alias '), 'the link outside: $alias');
		FileSystem.deleteFile('$dir/self');
		FileSystem.deleteFile('$outside/alias');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A path that leaves the root through a link and enters it again is judged up to the outermost root: the root met first
	 * on the way up does not hide the link above it, whether the path spells the root as configured or by its real name.
	 */
	@:pin('control')
	@:killer('M-STEPS-REENTERED-ROOT-ENDS-THE-WALK')
	public function testARootEnteredAgainThroughALinkHidesNoLink(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final outside: String = fixture();
		js.node.Fs.symlinkSync(Path.directory(dir), '$dir/up');
		js.node.Fs.symlinkSync(dir, '$outside/root');
		final again: String = 'up/${Path.withoutDirectory(dir)}/gen/release.hxml';
		final relative: String = GenerateStepsRun.throughLink(dir, [again]) ?? '';
		Assert.isTrue(relative.contains('symbolic link $dir/up '), 'the relative path: $relative');
		final absolute: String = GenerateStepsRun.throughLink('$outside/root', ['$dir/$again']) ?? '';
		Assert.isTrue(absolute.contains('symbolic link $dir/up '), 'the real path of an aliased root: $absolute');
		FileSystem.deleteFile('$dir/up');
		FileSystem.deleteFile('$outside/root');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A config directory itself named through a link inside it is the root where it is spelled so: the link is above what
	 * the configuration declares and refuses nothing.
	 */
	@:pin('control')
	@:killer('M-STEPS-ROOT-SPELLED-THROUGH-A-LINK')
	public function testARootNamedThroughItsOwnInnerLinkRefusesNothing(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		js.node.Fs.symlinkSync(Path.directory(dir), '$dir/up');
		Assert.isNull(GenerateStepsRun.throughLink('$dir/up/${Path.withoutDirectory(dir)}', ['gen/release.hxml']));
		FileSystem.deleteFile('$dir/up');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * An hxml that enters the config directory through a link standing outside it is below that directory: a link further
	 * down is refused before anything is deleted or run, and with none the generation is taken.
	 */
	@:pin('control')
	@:killer('M-STEPS-ROOT-ENTERED-THROUGH-A-LINK')
	public function testAnHxmlEnteringTheRootThroughALinkIsJudgedInside(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final outside: String = fixture();
		final far: String = fixture();
		js.node.Fs.symlinkSync(dir, '$outside/alias');
		js.node.Fs.symlinkSync(far, '$dir/out');
		File.saveContent('$far/a.hxml', '-cp .\n-main Main\n');
		final linked: OracleConfig = entry(dir, steps(program(['out/a.hxml'])));
		linked.hxml = '$outside/alias/out/a.hxml';
		final reason: String = OracleGeneration.prepare([linked]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('symbolic link $outside/alias/out '), 'the reason: $reason');
		Assert.isTrue(FileSystem.exists('$far/a.hxml'), 'the file the link reaches is not deleted');
		Assert.equals('', ran(dir), 'the program never ran');
		final plain: OracleConfig = entry(dir, steps(program(['gen/a.hxml'])));
		plain.hxml = '$outside/alias/gen/a.hxml';
		final ready: PreparedOracles = OracleGeneration.prepare([plain]);
		Assert.isNull(ready.oracles[0].unavailable, 'no link stands below the root: ${ready.notes}');
		FileSystem.deleteFile('$dir/out');
		FileSystem.deleteFile('$outside/alias');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(outside);
		CliFixture.removeDir(far);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * An absolute hxml spelled with `..` after a link names one file for the guard, the delete and the compile: the file the
	 * filesystem would reach through that spelling is left alone. A command line's hxml stays as spelled.
	 */
	@:pin('control')
	@:killer('M-STEPS-HXML-JUDGED-BY-ANOTHER-SPELLING')
	public function testAnHxmlSpelledPastALinkIsTheFileJudged(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		final far: String = fixture();
		FileSystem.createDirectory('$far/sub');
		File.saveContent('$far/a.hxml', '-cp .\n-main Main\n');
		js.node.Fs.symlinkSync('$far/sub', '$dir/ext');
		final spelled: String = '$dir/ext/../a.hxml';
		final declared: (generate: String) -> Array<OracleConfig> = generate ->
			TestConfigs.oracles(
				LintConfig.parse('{"compilerOracle":[{"hxml":"$spelled","dir":".","generate":$generate}]}', dir), new HaxeQueryPlugin()
			);
		final generate: String = GenerateStepsWriter.write(steps(program(['a.hxml'])), JsonFormat.instance.compactWriteOptions);
		final ready: PreparedOracles = OracleGeneration.prepare(declared(generate));
		Assert.isTrue(FileSystem.exists('$far/a.hxml'), 'the file beside the link\'s target is not deleted');
		Assert.isNull(ready.oracles[0].unavailable, 'the hxml in the config directory is the one taken: ${ready.notes}');
		Assert.equals('$dir/a.hxml', ready.oracles[0].hxml);
		Assert.equals(spelled, declared('"true"')[0].hxml, 'a command line keeps the spelling');
		FileSystem.deleteFile('$dir/ext');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(far);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A config directory spelled with `..` after a link is read through that link but joined as text, so its steps and its state
	 * would be those of another project: the run is refused before its prerequisite is asked, and that project keeps its files,
	 * its record and its epoch.
	 */
	@:pin('control')
	@:killer('M-STEPS-ROOT-SPELLED-PAST-A-LINK')
	@:killer('M-STEPS-ROOT-JUDGED-AFTER-ITS-NEEDS')
	@:killer('M-STEPS-ROOT-UNJUDGED-AT-THE-STEP')
	public function testARootSpelledPastALinkRefusesTheRun(): Void {
		#if (sys || nodejs)
		if (!posix()) {
			Assert.pass(NOT_POSIX);
			return;
		}
		final dir: String = fixture();
		final far: String = fixture();
		FileSystem.createDirectory('$far/sub');
		FileSystem.createDirectory('$dir/gen');
		js.node.Fs.symlinkSync('$far/sub', '$dir/ext');
		final declared: GenerateSteps = steps(program(['gen/a.hxml']));
		declared.clean = ['gen'];
		final other: OracleConfig = entry(dir, declared, []);
		other.hxml = '$dir/gen/a.hxml';
		Assert.isNull(OracleGeneration.prepare([other]).oracles[0].unavailable, 'the other project generates');
		OracleGeneration.release([other]);
		final owned: GenerationGroup = OracleGeneration.groupsOf([other])[0];
		final recorded: String = File.getContent(OracleGeneration.recordFile(owned));
		final epoch: String = File.getContent(OracleGeneration.epochFile(owned));
		File.saveContent('$dir/gen/kept.txt', 'x');
		final past: GenerateSteps = steps(program(['gen/a.hxml']));
		past.clean = ['gen'];
		past.needs = [{
			what: 'a check',
			run: [
				node(),
				'-e',
				"require('fs').writeFileSync(process.argv[1], '')",
				'$dir/asked.txt'
			]
		}];
		final config: OracleConfig = entry('$dir/ext/..', past, []);
		config.hxml = '$dir/gen/a.hxml';
		final spelled: GenerationGroup = OracleGeneration.groupsOf([config])[0];
		Assert.equals(OracleGeneration.stateDir(owned), OracleGeneration.stateDir(spelled), 'both spellings name one state');
		final reason: String = OracleGeneration.prepare([config]).oracles[0].unavailable ?? '';
		Assert.isTrue(reason.contains('crosses a symbolic link'), 'the reason: $reason');
		Assert.isFalse(FileSystem.exists('$dir/asked.txt'), 'the prerequisite is never asked');
		final record: String = OracleGeneration.recordFile(owned);
		Assert.equals(recorded, FileSystem.exists(record) ? File.getContent(record) : 'deleted', 'the other project\'s record survives');
		Assert.equals(epoch, File.getContent(OracleGeneration.epochFile(owned)), 'and so does its epoch');
		final step: String = GenerateStepsRun.before(past, '$dir/ext/..', []) ?? '';
		Assert.isTrue(step.contains('crosses a symbolic link'), 'the step itself refuses the directory too: $step');
		Assert.isTrue(FileSystem.exists('$dir/gen/kept.txt'), 'the other project\'s directory is not cleared');
		Assert.equals('', ran(far), 'the program never ran');
		FileSystem.deleteFile('$dir/ext');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(far);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * The root guard is the declarative form's too: a command line runs in the directory the filesystem reads the config
	 * through, so nothing of it is joined as text and it generates from a root spelled with `..` after a link.
	 */
	@:pin('control')
	@:killer('M-STEPS-ROOT-GUARD-ON-A-COMMAND-LINE')
	public function testACommandLineRunsFromARootSpelledPastALink(): Void {
		#if (sys || nodejs)
		if (!posix()) {
			Assert.pass(NOT_POSIX);
			return;
		}
		final dir: String = fixture();
		final far: String = fixture();
		FileSystem.createDirectory('$far/sub');
		js.node.Fs.symlinkSync('$far/sub', '$dir/ext');
		final config: OracleConfig = {
			hxml: '$dir/ext/../gen.hxml',
			dir: dir,
			defines: [],
			generate: {
				command: "printf '%s\\n' '-cp .' '-main Main' > gen.hxml && echo run >> runs.txt",
				root: '$dir/ext/..',
				inputs: [],
				probeDir: false
			}
		};
		final ready: PreparedOracles = OracleGeneration.prepare([config]);
		Assert.isNull(ready.oracles[0].unavailable, 'the command\'s hxml is taken: ${ready.notes}');
		Assert.equals('run', ran(far), 'it ran where the config was read');
		Assert.equals('', ran(dir), 'and not in the directory the spelling names');
		FileSystem.deleteFile('$dir/ext');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(far);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A `..` after a link refuses a root only when it leads to another directory: with the link's target in the config
	 * directory itself both spellings reach that directory, and the generation is taken.
	 */
	@:pin('control')
	@:killer('M-STEPS-ROOT-JUDGED-BY-ITS-SPELLING')
	public function testARootSpelledPastALinkThatStaysInsideIsTaken(): Void {
		#if (sys || nodejs)
		final dir: String = fixture();
		FileSystem.createDirectory('$dir/sub');
		js.node.Fs.symlinkSync('$dir/sub', '$dir/in');
		final config: OracleConfig = entry('$dir/in/..', steps(program(['gen/a.hxml'])));
		config.hxml = '$dir/gen/a.hxml';
		final ready: PreparedOracles = OracleGeneration.prepare([config]);
		Assert.isNull(ready.oracles[0].unavailable, 'both spellings name one directory: ${ready.notes}');
		Assert.equals('gen/a.hxml', ran(dir), 'the program ran there');
		FileSystem.deleteFile('$dir/in');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A directory holding a Main, spelled with `/` on every host as apq spells the paths of its messages.
	 */
	private static function fixture(): String {
		return Path.normalize(CliFixture.writeDir('oraclesteps', [{ name: 'Main.hx', source: MAIN }]));
	}

	/** The node binary this suite runs under: a program every host of the suite has, started with no shell. */
	private static function node(): String {
		return js.Node.process.execPath;
	}

	private static function program(args: Array<String>): Array<String> {
		return [node(), '-e', FAKE].concat(args);
	}

	private static function steps(run: Array<String>): GenerateSteps {
		return {
			run: run,
			clean: [],
			keep: [],
			write: [],
			hosts: [],
			needs: []
		};
	}

	/** The configuration of `steps` in `dir`; `inputs` declared makes a recorded generation current until one of them moves. */
	private static function entry(dir: String, steps: GenerateSteps, ?inputs: Array<String>): OracleConfig {
		return {
			hxml: '$dir/$HXML',
			dir: dir,
			defines: [],
			generate: {
				command: GenerateStepsWriter.write(steps, JsonFormat.instance.compactWriteOptions),
				root: dir,
				inputs: inputs,
				probeDir: false,
				steps: steps
			}
		};
	}

	/** The arguments of every run so far, one run per line, or empty when none ran. */
	private static function ran(dir: String): String {
		final path: String = '$dir/runs.txt';
		return FileSystem.exists(path) ? File.getContent(path).trim() : '';
	}

	/** The holder of `config`'s generation lock as a writer, or null when nobody holds it so. */
	private static function writer(config: OracleConfig): Null<LockOwner> {
		return OracleGenerationLock.writerOf(OracleGeneration.lockDir(OracleGeneration.groupsOf([config])[0]));
	}

	/**
	 * Whether this host has what the fixtures of a command line and of a root spelled past a link assume: a platform shell
	 * with `printf`, and a `..` after a symbolic link taken from the link's target. Windows has neither: it runs `cmd.exe`
	 * and resolves `..` in the text of a path.
	 */
	private static function posix(): Bool {
		return Sys.systemName() != 'Windows';
	}

}
