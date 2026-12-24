package unit.check.haxe.oracle;

import anyparse.check.haxe.oracle.OracleCache;
import anyparse.check.haxe.oracle.RejectedFixes;
import anyparse.query.Cli;
import anyparse.query.FileIdentity;
import anyparse.query.ProjectState;
import anyparse.query.cli.command.LintFixDriver;
import sys.io.File;

using StringTools;

#if (sys || nodejs)
import haxe.io.Path;
import sys.FileSystem;
#end

/**
 * What a recorded rejection outlives. While the edit, the file and the build's inputs are the same bytes the answer has to
 * stay "already rejected": after a typecheck of the project, under another spelling of the same path, and in a run whose
 * temp dir is a new one, as after a reboot.
 */
@:nullSafety(Strict) final class RejectedFixesLifetimeTest extends Test {

	#if (sys || nodejs)
	private static final BEFORE: String = 'class Main {\n\n\tstatic var v:Int = 1;\n\n\tstatic function main() {}\n\n}\n';
	private static final AFTER: String = BEFORE.replace('= 1', '= "x"');
	#end

	/** `apq oracle` changes no input of the recorded verdict, so it is no reason to compile the edit again. */
	@:pin('control')
	@:killer('M-FIXREJECT-ORACLE-COMMAND-ALWAYS-FORGETS')
	public function testARejectionOutlivesAnOracleRun(): Void {
		#if (sys || nodejs)
		withRejection(dir -> {
			final said: String = CliFixture.captureStderr(() -> Cli.run(['oracle', '$dir/Main.hx']));
			Assert.stringContains('1 of 1 configuration(s) typecheck', said);
			Assert.isTrue(RejectedFixes.recorded([config(dir)], '$dir/Main.hx', BEFORE, AFTER));
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** One file is one file: relative to another directory, with a dot segment or through a link to its project. */
	@:pin('control')
	@:killer('M-FIXREJECT-KEY-FILE-AS-SPELLED')
	@:killer('M-FIXREJECT-KEY-BUILD-DIR-AS-SPELLED')
	@:killer('M-FIXREJECT-KEY-HXML-AS-SPELLED')
	public function testARejectionAnswersEverySpellingOfTheFile(): Void {
		#if (sys || nodejs)
		withRejection(dir -> {
			final cwd: String = Sys.getCwd();
			final link: String = '$dir-link';
			js.node.Fs.symlinkSync(dir, link);
			CliFixture.always(() -> {
				Sys.setCwd(cwd);
				FileSystem.deleteFile(link);
			}, () -> {
				Assert.isTrue(RejectedFixes.recorded([config(dir)], '$dir/./Main.hx', BEFORE, AFTER), 'a dot segment');
				Assert.isTrue(RejectedFixes.recorded([config(link)], '$link/Main.hx', BEFORE, AFTER), 'through a link');
				final absolute: OracleConfig = { hxml: '$link/check.hxml', dir: link, defines: [] };
				Assert.isTrue(RejectedFixes.recorded([absolute], '$link/Main.hx', BEFORE, AFTER), 'its hxml named by an absolute path');
				Sys.setCwd(dir);
				Assert.isTrue(RejectedFixes.recorded([config(dir)], 'Main.hx', BEFORE, AFTER), 'relative to the project');
				Sys.setCwd(Path.directory(dir));
				Assert.isTrue(
					RejectedFixes.recorded([config(dir)], '${Path.withoutDirectory(dir)}/Main.hx', BEFORE, AFTER), 'relative to its parent'
				);
			});
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The temp dir is emptied at a reboot and differs between shells, so the record may not live there. */
	@:pin('control')
	@:killer('M-FIXREJECT-LEDGER-IN-TMPDIR')
	public function testARejectionOutlivesTheTempDir(): Void {
		#if (sys || nodejs)
		withRejection(dir -> {
			final previous: Null<String> = Sys.getEnv('TMPDIR');
			final fresh: String = CliFixture.writeDir('freshtmp', []);
			CliFixture.always(() -> {
				Sys.putEnv('TMPDIR', previous ?? '');
				CliFixture.removeDir(fresh);
			}, () -> {
				Sys.putEnv('TMPDIR', fresh);
				Assert.isTrue(RejectedFixes.recorded([config(dir)], '$dir/Main.hx', BEFORE, AFTER));
			});
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The record speaks for one state of the file: the same result reached from other bytes goes to the compiler. */
	@:pin('control')
	@:killer('M-FIXREJECT-KEY-IGNORES-SOURCE')
	public function testAnotherStateOfTheFileIsNotRecorded(): Void {
		#if (sys || nodejs)
		withRejection(dir -> Assert.isFalse(RejectedFixes.recorded([config(dir)], '$dir/Main.hx', BEFORE.replace('= 1', '= 2'), AFTER)));
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The ledger's directory ignores itself, so a fix run leaves nothing for the project to list in its own ignore file. */
	@:pin('control')
	@:killer('M-FIXREJECT-LEDGER-NOT-IGNORED')
	public function testTheLedgerIsIgnoredInTheProject(): Void {
		#if (sys || nodejs)
		withRejection(dir -> {
			final state: String = ProjectState.dirOf(FileIdentity.realPath(dir));
			Assert.equals('$state/oracle-rejects.json', FileIdentity.realPath(OracleCache.rejectsFile(config(dir))));
			final ignore: String = '$state/.gitignore';
			Assert.equals('*\n', FileSystem.exists(ignore) ? File.getContent(ignore) : 'missing');
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A build directory entered through a link outside its project still belongs to that project, not to the link's surroundings. */
	@:pin('control')
	@:killer('M-FIXREJECT-LEDGER-BY-LINK')
	public function testALinkedBuildDirectoryMeetsItsProjectsLedger(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree('rejectlink', [
			{ name: 'apq.json', source: '{}' },
			{ name: 'build/check.hxml', source: '-cp .\n' }
		]);
		final link: String = '$dir-link';
		js.node.Fs.symlinkSync('$dir/build', link);
		CliFixture.always(() -> {
			FileSystem.deleteFile(link);
			CliFixture.removeDir(dir);
		}, () ->
			Assert.equals(
				'${ProjectState.dirOf(FileIdentity.realPath(dir))}/oracle-rejects.json',
				FileIdentity.realPath(OracleCache.rejectsFile(config(link)))
			));
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** An hxml the build's own hxml includes is an input too, found from the build's directory wherever the process runs. */
	@:pin('control')
	@:killer('M-FIXREJECT-KEY-INPUTS-BY-PROCESS-CWD')
	public function testAChangedIncludedHxmlIsAskedAgain(): Void {
		#if (sys || nodejs)
		withRejection(dir -> {
			File.saveContent('$dir/check.hxml', 'more.hxml\n-main Main\n');
			File.saveContent('$dir/more.hxml', '-cp .\n');
			RejectedFixes.record([config(dir)], '$dir/Main.hx', BEFORE, AFTER, '');
			Assert.isTrue(RejectedFixes.recorded([config(dir)], '$dir/Main.hx', BEFORE, AFTER), 'recorded under the including hxml');
			File.saveContent('$dir/more.hxml', '-cp .\n-D more\n');
			Assert.isFalse(RejectedFixes.recorded([config(dir)], '$dir/Main.hx', BEFORE, AFTER));
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** Where the state directory cannot be made nothing is remembered: the run goes on, and what stands in its place is not touched. */
	@:pin('control')
	@:killer('M-FIXREJECT-LEDGER-WRITE-FAILURE-ESCAPES')
	public function testAnUnwritableStateDirectoryCostsACompileNeverAVerdict(): Void {
		#if (sys || nodejs)
		withRejection(dir -> {
			final state: String = ProjectState.dirOf(dir);
			CliFixture.removeDir(state);
			File.saveContent(state, 'a plain file');
			RejectedFixes.record([config(dir)], '$dir/Main.hx', BEFORE, AFTER, '');
			Assert.equals('a plain file', File.getContent(state));
			Assert.isFalse(RejectedFixes.recorded([config(dir)], '$dir/Main.hx', BEFORE, AFTER));
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A dry run puts the sources back, not the ledger: what it learned from the compiler is true of the real run after it. */
	@:pin('control')
	@:killer('M-FIXREJECT-LEDGER-IN-DRY-RUN-JOURNAL')
	public function testARejectionOutlivesADryRun(): Void {
		#if (sys || nodejs)
		withRejection(dir -> {
			final other: String = BEFORE.replace('= 1', '= true');
			Assert.equals(
				0, LintFixDriver.dryRun(true, () -> {
					RejectedFixes.record([config(dir)], '$dir/Main.hx', BEFORE, other, '');
					return 0;
				})
			);
			Assert.isTrue(RejectedFixes.recorded([config(dir)], '$dir/Main.hx', BEFORE, other));
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	#if (sys || nodejs)
	/** Runs `body` on a fixture project whose one recorded rejection turns `BEFORE` into `AFTER`; passes without a compiler. */
	private static function withRejection(body: (dir: String) -> Void): Void {
		final dir: String = CliFixture.writeDir('rejectlifetime', [
			{ name: 'Main.hx', source: BEFORE },
			{ name: 'check.hxml', source: '-cp .\n-main Main\n' },
			{ name: 'apq.json', source: '{"compilerOracle":"check.hxml"}' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(dir), () -> {
			if (!CompilerOracle.typecheck('check.hxml', dir).match(Confirmed)) {
				Assert.pass('haxe unavailable — skipped');
				return;
			}
			RejectedFixes.record([config(dir)], '$dir/Main.hx', BEFORE, AFTER, 'Main.hx:3: characters 23-26 : String should be Int');
			Assert.isTrue(RejectedFixes.recorded([config(dir)], '$dir/Main.hx', BEFORE, AFTER), 'the rejection is recorded');
			body(dir);
		});
	}

	private static function config(dir: String): OracleConfig {
		return { hxml: 'check.hxml', dir: dir, defines: [] };
	}
	#end

}
