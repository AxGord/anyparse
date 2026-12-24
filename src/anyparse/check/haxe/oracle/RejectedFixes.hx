package anyparse.check.haxe.oracle;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.core.ContentHash;
import anyparse.query.FileIdentity;
import anyparse.query.LintFixSafePass;
import anyparse.util.Compare;
import haxe.Exception;
import haxe.io.Path;
#if (sys || nodejs)
import sys.FileSystem;
import sys.io.File;
#end

/**
 * The one answer to "did the compiler already reject exactly this edit of this file, under these builds' current
 * inputs, in an earlier run": a persisted, CONTENT-KEYED ledger of rejected `--fix` candidates, one file per project.
 *
 * A key is the file's real path, the hash of its bytes before the edit and of its bytes after it, and — per build that
 * judged it — the build's identity and `OracleCache.inputsFingerprint`; every path in it is resolved, so a run that spells
 * the project another way asks for the same key. A candidate that no build rejected, a changed
 * byte, a changed hxml, define, library or compiler is a miss, so a stale record can only withhold a fix, never apply
 * one. A record also holds the hash of every other file the compiler's errors named, and stops holding once one of
 * them changes: an edit rejected because of a caller elsewhere is asked again after that caller is repaired. Every
 * doubt answers "not recorded", and an unwritable state directory costs a compile, never a verdict.
 *
 * It lives in the project (`OracleCache.rejectsFile`), so only a changed input or an explicit `forget` ends a record, and is
 * bounded: the oldest key goes past `MAX_RECORDED`.
 */
@:nullSafety(Strict) final class RejectedFixes {

	private static inline final MAX_RECORDED: Int = 4096;
	private static final FORMAT_TAG: String = 'apq-rejected-fixes v3';

	/**
	 * Whether `oracles` rejected the edit that turns `before` into `after` in an earlier run, under their current inputs, with
	 * every other file its errors named unchanged since. `whole`: the record that no part of the edit a bisect tried was kept.
	 */
	public static function recorded(oracles: Array<OracleConfig>, file: String, before: String, after: String, whole: Bool = false): Bool {
		#if (sys || nodejs)
		final key: Null<String> = keyOf(oracles, file, before, after, whole);
		return key != null
			&& ledgers(oracles).filter(path -> !OracleCache.rejectedKeys(path).exists(entry -> holds(entry, key))).length == 0;
		#else
		return false;
		#end
	}

	/**
	 * Remember that `oracles` rejected the edit that turns `before` into `after`, with `errors` the compiler's answer: the
	 * other files they name are the record's dependencies. Nothing is kept when a build's inputs cannot be told.
	 */
	public static function record(
		oracles: Array<OracleConfig>, file: String, before: String, after: String, errors: String, whole: Bool = false
	): Void {
		#if (sys || nodejs)
		final key: Null<String> = keyOf(oracles, file, before, after, whole);
		if (key == null) return;
		final entry: String = [key].concat(dependencies(oracles, file, errors)).join('\n');
		for (path in ledgers(oracles)) {
			final kept: Array<String> = OracleCache.rejectedKeys(path).filter(old -> old.split('\n')[0] != key);
			kept.push(entry);
			OracleCache.storeRejectedKeys(path, kept.length > MAX_RECORDED ? kept.slice(kept.length - MAX_RECORDED) : kept);
		}
		#end
	}

	/**
	 * Drop every recorded rejection of this project: the way out for one whose cause was repaired in a file the compiler's
	 * errors never named, which no input of its key can show.
	 */
	public static function forget(oracles: Array<OracleConfig>): Void {
		#if (sys || nodejs)
		for (path in ledgers(oracles)) OracleCache.dropRejectedKeys(path);
		#end
	}

	#if (sys || nodejs)
	/**
	 * Every file besides `file` that `errors` name, as its real path followed by the hash of its bytes now: what the rejection
	 * was observed against. A named file no build's compile directory holds is no dependency of this project.
	 */
	private static function dependencies(oracles: Array<OracleConfig>, file: String, errors: String): Array<String> {
		final own: String = FileIdentity.realPath(file);
		final out: Array<String> = [];
		for (named in LintFixSafePass.errorFiles(errors)) {
			var found: Null<String> = null;
			for (oracle in oracles) {
				final candidate: String = Path.isAbsolute(named) ? named : Path.join([OracleCache.compileDir(oracle), named]);
				if (found == null && FileSystem.exists(candidate)) found = candidate;
			}
			final path: Null<String> = found == null ? null : FileIdentity.realPath(found);
			if (path == null || path == own || out.contains(path)) continue;
			final text: Null<String> = try File.getContent(path) catch (_exception: Exception) null;
			if (text == null) continue;
			out.push(path);
			out.push(ContentHash.md5(text));
		}
		return out;
	}

	/** Whether a ledger `entry` records `key` with every dependency it names still holding the bytes it was rejected against. */
	private static function holds(entry: String, key: String): Bool {
		final lines: Array<String> = entry.split('\n');
		if (lines[0] != key) return false;
		var i: Int = 1;
		while (i + 1 < lines.length) {
			final text: Null<String> = try File.getContent(lines[i]) catch (_exception: Exception) null;
			if (text == null || ContentHash.md5(text) != lines[i + 1]) return false;
			i += 2;
		}
		return true;
	}

	/** The distinct project ledgers `oracles` belong to: a candidate is recorded in, and answered from, every one of them. */
	private static function ledgers(oracles: Array<OracleConfig>): Array<String> {
		final paths: Array<String> = oracles.map(OracleCache.rejectsFile);
		return [ for (i => path in paths) if (paths.indexOf(path) == i) path ];
	}

	private static function keyOf(oracles: Array<OracleConfig>, file: String, before: String, after: String, whole: Bool): Null<String> {
		if (oracles.length == 0) return null;
		final builds: Array<String> = [];
		for (oracle in oracles) {
			final dir: String = FileIdentity.realPath(oracle.dir ?? Sys.getCwd());
			final hxml: String = FileIdentity.canonical(dir, oracle.hxml);
			final inputs: Null<String> = OracleCache.inputsFingerprint(hxml, dir, oracle.defines);
			if (inputs == null) return null;
			builds.push('${OracleDeclaration.oracleKey({ hxml: hxml, dir: dir, defines: oracle.defines })}\n$inputs');
		}
		builds.sort(Compare.compareString);
		final scope: String = whole ? 'whole' : 'edit';
		final path: String = FileIdentity.realPath(file);
		return ContentHash.md5([FORMAT_TAG, scope, path, ContentHash.md5(before), ContentHash.md5(after)].concat(builds).join('\n'));
	}
	#end

}
