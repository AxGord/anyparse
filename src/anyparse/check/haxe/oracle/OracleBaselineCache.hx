package anyparse.check.haxe.oracle;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.haxe.oracle.OracleCache.OracleScan;
import anyparse.core.ContentHash;
import anyparse.core.TempScratch;
import anyparse.proc.ProcessRun;
import haxe.Exception;
import haxe.io.Path;
import sys.io.File;

/**
 * The one answer to "has an earlier run already typechecked this very input green, and what did that compile read": one
 * configuration's last green `-v` typecheck, kept in a file beside the verdict cache under the content fingerprint of its
 * input (`OracleCache.scanned`), so the processes one project run is split into do not each compile the same baseline.
 *
 * Green only: a stale green verdict can at worst blame an edit for an older failure and withhold it, while a stale red one
 * would drop a build from judging. It is stored only when each file it read is one the fingerprint hashed; what the
 * fingerprint cannot see (`OracleCache`'s holes) can still make that list stale, so it answers the coverage of a report alone
 * (`OracleRunMemo.coverageRun`). `OracleRunMemo` decides when a run may read it. Nothing is kept in the process.
 */
@:nullSafety(Strict) final class OracleBaselineCache {

	/** The scheme tag in every key: bump it and every stored record misses. */
	private static final FORMAT_TAG: String = 'apq-oracle-baseline v1';

	/** The green `-v` typecheck stored for `oracle` under the input `fingerprint` names; null for any other record. */
	public static function load(oracle: OracleConfig, fingerprint: String): Null<ProcessRun> {
		#if (sys || nodejs)
		final record: Null<OracleBaselineRecord> = try
			OracleBaselineRecordParser.parse(File.getContent(recordFile(oracle)))
		catch (exception: Exception)
			null;
		return record != null && record.key == keyOf(oracle, fingerprint) ? record.verbose : null;
		#else
		return null;
		#end
	}

	/**
	 * Store `run`, the `-v` typecheck of `oracle` whose input `scan` fingerprinted, when it is green and parsed only files that
	 * scan hashed. A failed write stores nothing and is no error: the next run compiles again.
	 */
	public static function store(oracle: OracleConfig, scan: OracleScan, run: ProcessRun): Void {
		#if (sys || nodejs)
		if (!green(run) || !OracleCache.readsHashed(oracle.dir ?? Sys.getCwd(), OracleCoverage.parsedPaths(run.out), scan.hashed)) return;
		// in the schema's key order, with no held null: the engine's writer spells it without the generated writer's copy
		final record: OracleBaselineRecord = {
			key: keyOf(oracle, scan.fingerprint),
			verbose: {
				status: 0,
				out: run.out,
				err: run.err,
				failure: run.failure,
				overflowed: run.overflowed
			}
		};
		// staged under this process's name and renamed, so a concurrent reader meets the old record or the new one whole
		final staged: String = TempScratch.slot(stem(oracle), '.staged');
		try {
			File.saveContent(staged, haxe.Json.stringify(record)); // noqa: avoid-haxe-json
			sys.FileSystem.rename(staged, recordFile(oracle));
		} catch (exception: Exception) { // noqa: swallowed-exception
			// a record that cannot be written costs the next run a compile, never this run its answer
		}
		#end
	}

	/** Where the baseline of `oracle` is kept: one file per configuration of one tree, however often its input changes. */
	public static function recordFile(oracle: OracleConfig): String {
		return #if (sys || nodejs) Path.join([TempScratch.root(), '${stem(oracle)}.json']) #else '' #end;
	}

	/**
	 * Drop the baseline kept for `oracle`: its checkout has met another state without a green compile to replace the baseline — the
	 * answer came from another checkout's compile, or was a rejection — and the files the fingerprint cannot see may have changed since.
	 */
	public static function forget(oracle: OracleConfig): Void {
		#if (sys || nodejs)
		try sys.FileSystem.deleteFile(recordFile(oracle)) catch (exception: Exception) { // noqa: swallowed-exception
			// there is none
		}
		#end
	}

	private static inline function green(run: ProcessRun): Bool {
		return run.status == 0 && run.failure == '' && !run.overflowed;
	}

	private static function keyOf(oracle: OracleConfig, fingerprint: String): String {
		return ContentHash.md5([FORMAT_TAG, OracleDeclaration.oracleKey(oracle), fingerprint].join('\n'));
	}

	private static function stem(oracle: OracleConfig): String {
		return 'apq-oracle-baseline-${ContentHash.md5(OracleDeclaration.oracleKey(oracle))}';
	}

}
