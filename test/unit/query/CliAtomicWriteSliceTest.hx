package unit.query;

#if (sys || nodejs)
import sys.FileSystem;
import sys.io.File;
#end
import anyparse.query.Cli;
import anyparse.query.cli.CliIo;
import anyparse.query.cli.WriteFailure;
import unit.cli.CliFixture;

using Lambda;
using StringTools;

/**
 * The one seat every `apq` write goes through, and the two failures it had none of.
 *
 * `writeFile` was reached UNCAUGHT from every call site, so one unwritable file took the whole run
 * down with a raw host error, no summary line, and part of the tree already rewritten: `lint --fix`
 * over three files with the second read-only rewrote the first, died on the second, and never
 * reached the third. And the write itself was `File.saveContent`, which opens with TRUNCATION, so
 * a write that fails part way leaves the source file destroyed rather than unchanged. On a volume
 * filled to zero free blocks, `fmt --write` over a handful of files reported some rewritten and
 * some failed, and left the failed ones at 0 bytes — the per-file catch turns the crash into a
 * message and then goes on to zero the next file.
 *
 * Neither condition can be staged from inside a test process: a full filesystem needs a
 * filesystem, and the sentence the run prints goes to `Sys.stderr`, a raw fd on hxnodejs that no
 * in-process assertion can read. So every pin here is on a PROPERTY instead — the exit code `run`
 * answers, the bytes on disk after a refused write, and the staging path itself, blocked with a
 * directory so that the stage fails at exactly the point a full disk would have made it fail.
 *
 * At base: the two run-level pins ERROR, the uncaught `EACCES` never reaching their
 * assertions at all; the staging pin FAILS on both of its own; the other three pass. Those three
 * are green at base BY CONSTRUCTION and say so on their own doc — an in-place write kept a file's
 * mode, wrote THROUGH a symlink, and refused a read-only file for free, and a rename does none of
 * the three — so each is proved by MUTATION instead. Dropping the mode copy flips exactly the mode
 * pin; dropping the `fullPath` resolution flips exactly the symlink pin; removing the writability
 * probe flips the pins of a file that does not open for writing. Collapsing `writeFiles` to a loop
 * of `writeFile` flips exactly the change-set pin and leaves the run-level one green, which is what
 * tells the batch staging apart from the catch it rides on.
 */
@:nullSafety(Strict) final class CliAtomicWriteSliceTest extends Test {

	#if (sys || nodejs)
	/** The permission half of a `FileStat.mode`. */
	private static inline final PERMISSION_BITS: Int = 0xFFF;

	/**
	 * 0755 — a mode no umask produces by accident, so a lost one cannot look like the default.
	 */
	private static inline final EXECUTABLE_MODE: Int = 0x1ED;

	/** A file the writer would reformat — the shape `fmt --write` acts on. */
	private static final DRIFTED: String = 'class D {\n    public function new() {}\n}\n';
	#end

	/**
	 * An unwritable file is a diagnostic and an exit code, not a crash.
	 *
	 * RED at base, and not by this assertion: the uncaught `EACCES` escapes `Cli.run`, so utest
	 * records an ERROR for the test and the line below is never reached at all.
	 */
	public function testAnUnwritableFileNoLongerTakesTheRunDown(): Void {
		#if (sys || nodejs)
		final dir: String = fixtureTree();
		CliFixture.unwritable('$dir/B.hx');
		Assert.notEquals(0, Cli.run(['lint', dir, '--rule', 'unused-local', '--fix', '--no-oracle']));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A change set is written whole, or not at all.
	 *
	 * The same three files twice. With one blocked, the run writes NONE of them; with none, it writes ALL three
	 * — and the second half is what stops the first from being a statement about a tree nothing ever
	 * touched. At base neither half is reached: the uncaught `EACCES` escapes `Cli.run` and the test
	 * ERRORS before any assertion runs. The discriminating measurement is the MUTATION — collapse
	 * `writeFiles` to a loop of `writeFile` and the blocked run rewrites A, fails on B and never sees
	 * C, so `changedSince` answers 1 where this asserts 0, while the run-level pin beside it stays
	 * green. That is what tells the batch staging apart from the central catch it rides on.
	 *
	 * The two `stagedLeftovers` assertions are green at base by construction — `.apq-tmp` never
	 * existed there — and stay green under that mutation too. They guard the discard paths, which
	 * nothing else here reaches.
	 */
	public function testAChangeSetIsWrittenWholeOrNotAtAll(): Void {
		#if (sys || nodejs)
		final blocked: String = fixtureTree();
		CliFixture.unwritable('$blocked/B.hx');
		final before: Map<String, String> = snapshot(blocked);
		Assert.notEquals(0, Cli.run(['lint', blocked, '--rule', 'unused-local', '--fix', '--no-oracle']));
		Assert.equals(0, changedSince(before), 'one unwritable member leaves the whole set unwritten');
		Assert.equals(0, stagedLeftovers(blocked), 'and no staging temporary is left behind');
		CliFixture.removeDir(blocked);
		final open: String = fixtureTree();
		final openBefore: Map<String, String> = snapshot(open);
		Assert.equals(0, Cli.run(['lint', open, '--rule', 'unused-local', '--fix', '--no-oracle']));
		Assert.equals(3, changedSince(openBefore), 'with nothing blocked the identical run writes every one of them');
		Assert.equals(0, stagedLeftovers(open), 'a successful write leaves no staging temporary either');
		CliFixture.removeDir(open);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A write that cannot be STAGED leaves its target byte-identical.
	 *
	 * The condition staging exists for — a write that fails part way — needs a full filesystem,
	 * which a test process cannot arrange. What it CAN arrange is the staging path itself: a
	 * directory sitting where the temporary would go makes the stage fail with `EISDIR` at exactly
	 * the point `ENOSPC` would, and the target has to come back untouched. That pins both halves of
	 * the mechanism at once — the target file is never opened, and the temporary is the sibling
	 * `<target>.apq-tmp`.
	 *
	 * RED at base, which writes straight into the target and has no idea the blocked path exists.
	 */
	public function testAStagingFailureLeavesTheTargetUntouched(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('apq_stage_block', [{ name: 'D.hx', source: DRIFTED }]);
		CliFixture.unwritable('$dir/D.hx');
		Assert.notEquals(0, Cli.run(['fmt', '$dir/D.hx', '--write']));
		Assert.equals(DRIFTED, File.getContent('$dir/D.hx'), 'the target keeps every byte it had');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A module written into a directory that does not exist yet gets the directory, the way `mkdir -p` does: `new`,
	 * `extract-interface --out` and `extract-superclass --out` — the ops that create a file — all write through
	 * `writeFiles`, so all three now create the missing ancestors, and every other op writes a file that is already there.
	 *
	 * RED at base: each one died on `ENOENT … <path>.apq-tmp` and wrote nothing (N42 met it on `hxq new` of a fresh
	 * package directory).
	 */
	@:pin('control')
	@:killer('M-WRITE-DIR-UNCREATED')
	public function testAWriteIntoAMissingDirectoryCreatesIt(): Void {
		#if (sys || nodejs)
		final source: String = 'class C {\n\n\tpublic function new() {}\n\n\tpublic function f():Int {\n\t\treturn 1;\n\t}\n\n}\n';
		final dir: String = CliFixture.writeDir('apq_stage_mkdir', [{ name: 'C.hx', source: source }]);
		Assert.equals(0, Cli.run(['new', '$dir/a/b/Fresh.hx', '--kind', 'class', '--write']));
		Assert.isTrue(FileSystem.exists('$dir/a/b/Fresh.hx'), '`new` creates the missing directories');
		Assert.equals(0, Cli.run(['extract-interface', '$dir/C.hx', 'IC', '--out', '$dir/i/IC.hx', '--write']));
		Assert.isTrue(FileSystem.exists('$dir/i/IC.hx'), '`extract-interface --out` does too');
		Assert.equals(0, stagedLeftovers('$dir/a/b'), 'and leaves no staging temporary there');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A change set that is not written takes back the directories it created for itself: one member needing `n1/n2`,
	 * another whose staging slot is blocked by a directory, and the run leaves neither the files nor `n1` behind.
	 *
	 * GREEN AT BASE BY CONSTRUCTION — the base never created a directory, it failed on the first member instead. Proved by
	 * MUTATION: dropping the directory cleanup from the staging failure path leaves `n1` behind and flips this test.
	 */
	@:pin('control')
	@:killer('M-WRITE-DIR-KEPT')
	public function testAFailedChangeSetRemovesTheDirectoriesItCreated(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('apq_stage_mkdir_undo', [{ name: 'D.hx', source: DRIFTED }]);
		CliFixture.unwritable('$dir/D.hx');
		final failed: Bool = try {
			CliIo.writeFiles([
				{ path: '$dir/n1/n2/A.hx', content: 'class A {}\n' },
				{ path: '$dir/D.hx', content: 'class D {}\n' }
			]);
			false;
		} catch (exception: haxe.Exception) {
			true;
		};
		Assert.isTrue(failed, 'the blocked member fails the set');
		Assert.isFalse(FileSystem.exists('$dir/n1'), 'and the directories staged for the other member are gone');
		Assert.equals(DRIFTED, File.getContent('$dir/D.hx'), 'the blocked target keeps every byte it had');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * The file's permission bits survive the rewrite.
	 *
	 * GREEN AT BASE BY CONSTRUCTION, and it has to be said out loud: `File.saveContent` truncates a
	 * file in place and never touches its mode, so this control cannot go red against the code it
	 * replaces. It guards the REPAIR instead — a rename installs a temporary created under the
	 * process umask, so without `stageWrite`'s mode copy an 0755 file comes back 0644. Proved by
	 * MUTATION: dropping the `chmodSync` line flips this test, and of the six here only this one.
	 *
	 * Asserted together with the rewrite, so a run that did nothing cannot satisfy it.
	 *
	 * Guarded `#if (sys || nodejs)` like the rest of this file, while the copy it pins is `#if
	 * nodejs` — `sys.FileSystem` exposes no chmod. Nothing builds `Cli` for another sys target, so
	 * the two conditions cannot disagree in practice; the test's is the one stating what the seat
	 * OUGHT to do everywhere.
	 */
	public function testTheFilesModeSurvivesTheRewrite(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('apq_stage_mode', [{ name: 'D.hx', source: DRIFTED }]);
		final target: String = '$dir/D.hx';
		Sys.command('chmod', ['755', target]);
		if (mode(target) != EXECUTABLE_MODE) {
			CliFixture.removeDir(dir);
			Assert.pass('this filesystem does not carry permission bits — skipped');
			return;
		}
		Assert.equals(0, Cli.run(['fmt', target, '--write']));
		Assert.notEquals(DRIFTED, File.getContent(target), 'the file was actually rewritten');
		Assert.equals(EXECUTABLE_MODE, mode(target), 'and came back with the mode it had');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A symlinked target stays a symlink, and its file gets the bytes.
	 *
	 * GREEN AT BASE BY CONSTRUCTION, like the mode control above: `File.saveContent` writes
	 * THROUGH a symlink, while a rename replaces it with a regular file and the link is gone.
	 * `stageWrite` resolves the path first so the rename lands on the file the in-place write would
	 * have hit. Proved by MUTATION: dropping the `FileSystem.fullPath` resolution flips this test,
	 * and of the six here only this one.
	 */
	public function testASymlinkedTargetStaysASymlink(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('apq_stage_link', [{ name: 'D.hx', source: DRIFTED }]);
		final link: String = '$dir/L.hx';
		if (Sys.command('ln', ['-s', 'D.hx', link]) != 0 || Sys.command('test', ['-L', link]) != 0) {
			CliFixture.removeDir(dir);
			Assert.pass('this host does not make symlinks — skipped');
			return;
		}
		Assert.equals(0, Cli.run(['fmt', link, '--write']));
		Assert.equals(0, Sys.command('test', ['-L', link]), 'the link is still a link');
		Assert.notEquals(DRIFTED, File.getContent('$dir/D.hx'), 'and the file it points at carries the rewrite');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * `chmod 444` still stops the write of every user it stops in place, which a bare stage-and-rename would not have; root
	 * writes such a file in place, so root's run rewrites it.
	 *
	 * `rename(2)` needs write permission on the DIRECTORY, not on the file, so a naked
	 * stage-and-rename silently replaces a read-only file that `File.saveContent` refuses — on node
	 * directly, the in-place write throws `EACCES` while the temporary and rename succeed and leave
	 * the file at 0644. `stageWrite` asks the kernel the same question by opening the target for
	 * append, which writes nothing.
	 *
	 * GREEN AT BASE BY CONSTRUCTION, and deliberately so: it is driven through `fmt`, the one op that
	 * already caught its write, so the base run reports the same refusal for a different reason. Its
	 * whole job is to stop the rename from taking that refusal away, and the only proof of that is
	 * the MUTATION — with the append probe removed the run exits 0 and the locked file comes back
	 * rewritten and 0644. The pin below holds the same probe where the user is root.
	 */
	public function testAReadOnlyFileIsStillRefused(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('apq_stage_ro', [{ name: 'D.hx', source: DRIFTED }]);
		final target: String = '$dir/D.hx';
		Sys.command('chmod', ['444', target]);
		final refused: Bool = try {
			File.append(target, true).close();
			false;
		} catch (exception: haxe.Exception) {
			true;
		};
		Assert.equals(refused, Cli.run(['fmt', target, '--write']) != 0, 'the run fails exactly where an in-place write does');
		Assert.equals(refused, File.getContent(target) == DRIFTED, 'a refused file keeps every byte it had');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A target the kernel does not open for writing is refused, though a rename would replace it. A socket is one for every
	 * user, root included, where a read-only file stops everyone but root.
	 */
	@:pin('control')
	@:killer('M-WRITE-UNOPENABLE-REPLACED')
	public function testATargetNoUserCanOpenIsRefusedNotReplaced(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('apq_stage_unopenable', [{ name: 'D.hx', source: DRIFTED }]);
		final target: String = '$dir/D.hx';
		CliFixture.unopenable(target);
		final refused: Bool = try {
			CliIo.writeFiles([{ path: target, content: 'class D {}\n' }]);
			false;
		} catch (exception: WriteFailure) {
			true;
		};
		Assert.isTrue(refused, 'the write fails');
		Assert.isTrue(js.node.Fs.lstatSync(target).isSocket(), 'and what stood there still does');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('needs nodejs');
		#end
	}

	/**
	 * A change set that names one file twice — `./` in one spelling, a symlink in another — is refused before anything is
	 * written: both members stage beside the one real file, so the first rename used to land and the second died on a
	 * temporary that was already gone, leaving a half-written set.
	 *
	 * A refusal that came late would show as the first member's text already on disk.
	 */
	@:pin('control')
	@:killer('M-WRITE-SAME-TARGET-BY-SPELLING')
	public function testAChangeSetNamingOneFileTwiceIsRefusedBeforeAnythingIsWritten(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('apq_stage_twice', [{ name: 'D.hx', source: DRIFTED }, { name: 'E.hx', source: DRIFTED }]);
		final dotted: Bool = try {
			CliIo.writeFiles([
				{ path: '$dir/D.hx', content: 'class D {}\n' },
				{ path: '$dir/./D.hx', content: 'class D {\n}\n' }
			]);
			false;
		} catch (exception: WriteFailure) {
			true;
		};
		Assert.isTrue(dotted, 'the second spelling of D.hx fails the set');
		Assert.equals(DRIFTED, File.getContent('$dir/D.hx'), 'and D.hx keeps every byte it had');
		#if nodejs
		js.node.Fs.symlinkSync('$dir/E.hx', '$dir/L.hx');
		final linked: Bool = try {
			CliIo.writeFiles([
				{ path: '$dir/E.hx', content: 'class E {}\n' },
				{ path: '$dir/L.hx', content: 'class E {\n}\n' }
			]);
			false;
		} catch (exception: WriteFailure) {
			true;
		};
		Assert.isTrue(linked, 'a symlink to E.hx is the same member');
		Assert.equals(DRIFTED, File.getContent('$dir/E.hx'), 'and E.hx keeps every byte it had');
		#end
		Assert.equals(0, stagedLeftovers(dir), 'no staging temporary is left behind');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Two letter-case spellings of one existing file are one member on a case-insensitive volume: the set is refused whole
	 * and the file keeps its bytes. Plain `realpathSync` hands the caller's case back, so the spellings keyed apart, shared
	 * one staging temporary and the second content replaced the first before the second rename failed. Skipped where the
	 * fixture's volume tells the two spellings apart.
	 */
	@:pin('control')
	@:killer('M-FILE-IDENTITY-PLAIN-REALPATH')
	public function testACaseSpellingOfAnExistingFileIsTheSameMember(): Void {
		#if nodejs
		final dir: String = CliFixture.writeDir('apq_stage_case', [{ name: 'D.hx', source: DRIFTED }]);
		if (!FileSystem.exists('$dir/d.hx')) {
			CliFixture.removeDir(dir);
			Assert.pass('a case-sensitive volume has no second spelling');
			return;
		}
		final refused: Bool = try {
			CliIo.writeFiles([
				{ path: '$dir/D.hx', content: 'class D {}\n' },
				{ path: '$dir/d.hx', content: 'class D {\n}\n' }
			]);
			false;
		} catch (exception: WriteFailure) {
			true;
		};
		Assert.isTrue(refused, 'the second spelling fails the set');
		Assert.equals(DRIFTED, File.getContent('$dir/D.hx'), 'and the file keeps every byte it had');
		Assert.equals(0, stagedLeftovers(dir), 'no staging temporary is left behind');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('needs nodejs');
		#end
	}

	#if (sys || nodejs)
	/**
	 * Three canonical files with one `unused-local` each: `lint --fix`
	 * rewrites all three, so a count of changed files measures the run.
	 */
	private static function fixtureTree(): String {
		return CliFixture.writeDir('apq_stage_set', [
			{ name: 'A.hx', source: fixable('A') },
			{ name: 'B.hx', source: fixable('B') },
			{ name: 'C.hx', source: fixable('C') }
		]);
	}

	/** One canonical module named `name` carrying exactly one `unused-local` finding. */
	private static function fixable(name: String): String {
		return 'class $name {\n\n\tpublic function new() {}\n\n\tpublic function foo():Int {\n\t\tfinal unusedLocal:Int = 5;'
			+ '\n\t\treturn 1;\n\t}\n\n}\n';
	}

	/** `path`'s permission bits. */
	private static function mode(path: String): Int {
		return FileSystem.stat(path).mode & PERMISSION_BITS;
	}

	/** Every `.hx` under `dir`, by path. */
	private static function snapshot(dir: String): Map<String, String> {
		return [ for (entry in FileSystem.readDirectory(dir)) if (entry.endsWith('.hx')) '$dir/$entry' => File.getContent('$dir/$entry') ];
	}

	/** How many of `before`'s files hold different bytes now. */
	private static function changedSince(before: Map<String, String>): Int {
		var changed: Int = 0;
		for (path => source in before) if (File.getContent(path) != source) changed++;
		return changed;
	}

	/** Staging temporaries still in `dir`, the directories `CliFixture.unwritable` made apart — every write path removes its own. */
	private static function stagedLeftovers(dir: String): Int {
		return FileSystem.readDirectory(dir).count(entry -> entry.endsWith('.apq-tmp') && !FileSystem.isDirectory('$dir/$entry'));
	}
	#end

}
