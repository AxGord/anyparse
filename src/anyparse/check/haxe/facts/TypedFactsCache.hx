package anyparse.check.haxe.facts;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.haxe.oracle.CheckoutRoot;
import anyparse.check.haxe.oracle.OracleBaselineCache;
import anyparse.check.haxe.oracle.OracleCache;
import anyparse.check.haxe.oracle.OracleCoverage;
import anyparse.check.haxe.oracle.OracleDeclaration;
import anyparse.check.haxe.oracle.OracleGeneration;
import anyparse.check.haxe.oracle.OracleSlots;
import anyparse.check.haxe.oracle.ReachBuildsCache;
import anyparse.core.ContentHash;
import anyparse.core.FileLines;
import anyparse.core.PhaseTimings;
import anyparse.core.TempScratch;
import anyparse.proc.ProcessRun;
import anyparse.query.ReachLiveness.ReachConfiguration;
import haxe.Exception;
import haxe.io.Path;
import sys.io.File;
import sys.io.FileInput;

/**
 * The key one configuration's facts compile is stored under, the directory it compiles from, and every source its fingerprint
 * hashed.
 */
typedef TypedFactsKey = { var slot: OracleSlotKey; var base: String; var hashed: Map<String, String>; }

/** What the compile that carried a facts hook answered besides the facts: its `-v` typecheck and its build. */
typedef TypedFactsRidden = { var verbose: ProcessRun; var configuration: ReachConfiguration; }

/**
 * A stored facts compile as its record names it: the file of its dump and the md5 that had, and what the compile answered
 * besides (`TypedFactsRidden`).
 */
typedef TypedFactsStored = { final dump: String; final digest: String; final ridden: TypedFactsRidden; }

/**
 * The one answer to "has an earlier run already compiled the facts of this very input": a facts compile kept under the OS temp root
 * as the dump the hook wrote and a record naming the dump's md5 beside the `-v` typecheck and the build the same compile answered,
 * under the content fingerprint of its input (`OracleCache.scanned`) joined with a hash of the code that wrote it. Another checkout
 * of the same content reads it when the files beside the sources agree too (`OracleDataFiles`), its paths then its own
 * (`CheckoutRoot`). Stored only when the input hashed alike before and after the compile and every file the compile parsed is one the
 * fingerprint hashed; read only under the fingerprint the input hashes to now. It has the verdict cache's holes (`OracleCache`),
 * so a `--fix` run asks it only of the tree it began on (`OracleRunMemo.readsStored`); nothing is kept in the process.
 */
@:nullSafety(Strict) final class TypedFactsCache {

	/**
	 * How many inputs one configuration's facts are kept for: the tree a slice began from, which every gate reads again, beside the
	 * trees in work. A dump of a large build is hundreds of megabytes, so the number is small.
	 */
	private static inline final KEPT_DUMPS: Int = 4;

	/** The scheme tag in every key: bump it and every stored record misses. */
	private static final FORMAT_TAG: String = 'apq-typed-facts v2';

	/**
	 * The key of each configuration of `oracles` in order, `engine` naming the code that writes the facts, a source every
	 * configuration reads hashed once; null for one that is unavailable, raced its generation, or cannot be fingerprinted,
	 * and for every one when a generation the list needs is not current.
	 */
	public static function keys(oracles: Array<OracleConfig>, engine: String): Array<Null<TypedFactsKey>> {
		return PhaseTimings.measure('typed facts fingerprint', keysOf.bind(oracles, engine));
	}

	/**
	 * The record stored for `oracle` under `key`, by this checkout or by another of the same content, its paths then this one's;
	 * its dump is left unread (`dump`) so a run holds one dump at a time. Null otherwise and for a record of any other shape.
	 */
	public static function load(oracle: OracleConfig, key: TypedFactsKey): Null<TypedFactsStored> {
		#if (sys || nodejs)
		final stem: Null<String> = slots(oracle).find(key.slot, OracleBaselineCache.forget.bind(oracle));
		return stem == null ? null : try loadFrom(stem, key.base) catch (exception: Exception) null;
		#else
		return null;
		#end
	}

	/**
	 * The dump `stored` names, open a line at a time, or null when the file is gone or now hashes otherwise — another
	 * run replaced it. It is hashed and read through one open file, so a replacement after the hash is never what is read.
	 */
	public static function dump(stored: TypedFactsStored): Null<FileLines> {
		#if (sys || nodejs)
		final lines: Null<FileLines> = try FileLines.open(stored.dump) catch (exception: Exception) null;
		if (lines == null || lines.md5() == stored.digest) return lines;
		lines.close();
		return null;
		#else
		return null;
		#end
	}

	/**
	 * Store the file `facts`, the facts the compile of `oracle` wrote, with what it answered besides (`ridden`), when its sources had one
	 * key when the compile began (`before`) and once it ended (`after`), and every file the compile parsed is one that key
	 * hashed: any other can change with no key changing. Another checkout of the same content may read it only when the files beside the
	 * sources agreed too and the dump names this checkout nowhere. A failed
	 * write stores nothing and is no error: the next run compiles again.
	 */
	public static function store(
		oracle: OracleConfig, before: Null<TypedFactsKey>, after: Null<TypedFactsKey>, facts: String, ridden: TypedFactsRidden
	): Void {
		#if (sys || nodejs)
		if (before == null || after == null) return;
		final key: TypedFactsKey = before;
		final now: OracleSlotKey = after.slot;
		if (
			key.slot.sources != now.sources
			|| !OracleCache.readsHashed(key.base, OracleCoverage.parsedPaths(ridden.verbose.out), key.hashed)
		)
			return;
		final data: Null<String> = key.slot.data == now.data ? now.data : null;
		write(oracle, { bound: now.bound, sources: now.sources, data: data }, key.base, facts, ridden);
		#end
	}

	/**
	 * Forget which facts the checkout of `oracle` had last, whatever engine wrote them, for it has met another state since: the
	 * typecheck stored beside them would answer the baseline of a tree whose files beside the sources changed meanwhile.
	 */
	public static function forget(oracle: OracleConfig): Void {
		slots(oracle).forget(boundOf(oracle));
	}

	/** Where the facts of `oracle` are kept (`stem`), one record and one dump per input. */
	public static function directory(oracle: OracleConfig): String {
		return Path.join([TempScratch.root(), stem(oracle)]);
	}

	/** `keys`'s answer. */
	private static function keysOf(oracles: Array<OracleConfig>, engine: String): Array<Null<TypedFactsKey>> {
		#if (sys || nodejs)
		final hashes: Map<String, String> = [];
		for (group in OracleGeneration.groupsOf(oracles)) if (OracleGeneration.staleness(group, hashes) != null)
			return [ for (_ in oracles) null ];
		final contents: Map<String, String> = [];
		final walks: Map<String, Map<String, String>> = [];
		return [ for (oracle in oracles) {
			final scan: Null<OracleScan> = oracle.unavailable == null && oracle.raced == null
				? OracleCache.scanned(oracle.hxml, oracle.dir, oracle.defines, contents, walks) : null;
			scan == null
				? null
				: {
					slot: slotOf(oracle, engine, scan.fingerprint, OracleCache.dataOf(scan, oracle.hxml, oracle.dir, contents)),
					base: oracle.dir ?? Sys.getCwd(),
					hashed: scan.hashed
				};
		} ];
		#else
		return [ for (_ in oracles) null ];
		#end
	}

	/**
	 * The name of the directory of `oracle`'s facts: a hash of its hxml's file name and its defines, not of its directory, so the
	 * trees of one project share the dumps kept per configuration and the disk holds `KEPT_DUMPS` of them however many trees ran.
	 */
	private static function stem(oracle: OracleConfig): String {
		return 'apq-typed-facts-${ContentHash.md5([Path.withoutDirectory(oracle.hxml)].concat(oracle.defines).join(' '))}';
	}

	private static function slots(oracle: OracleConfig): OracleSlots {
		return new OracleSlots(stem(oracle), KEPT_DUMPS);
	}

	/** The key of `oracle`'s facts of the sources `fingerprint` names, beside which lie the files of the digest `data`. */
	private static function slotOf(oracle: OracleConfig, engine: String, fingerprint: String, data: Null<String>): OracleSlotKey {
		return { bound: '${boundOf(oracle)}-$engine', sources: ContentHash.md5([FORMAT_TAG, engine, fingerprint].join('\n')), data: data };
	}

	/** What the name of every engine's last facts of `oracle` begins with (`forget`). */
	private static function boundOf(oracle: OracleConfig): String {
		return ContentHash.md5([FORMAT_TAG, OracleDeclaration.oracleKey(oracle)].join('\n'));
	}

	#if (sys || nodejs)
	/** `load`'s answer from the entry `stem`, read by the checkout at `base`; it may throw on a record of no shape the parser foresaw. */
	private static function loadFrom(stem: String, base: String): Null<TypedFactsStored> {
		final text: String = File.getContent(OracleSlots.recordOf(stem));
		final record: TypedFactsRecord = TypedFactsRecordParser.parse(OracleSlots.shared(stem) ? new CheckoutRoot(base).lower(text) : text);

		final configuration: Null<ReachConfiguration> = ReachBuildsCache.configurationOf(record.configuration);
		if (configuration == null) return null;
		final run: ProcessRun = record.verbose;
		return {
			dump: OracleSlots.payloadOf(stem),
			digest: record.facts,
			ridden: {
				verbose: {
					status: run.status,
					out: run.out,
					err: run.err,
					failure: run.failure,
					overflowed: run.overflowed
				},
				configuration: configuration
			}
		};
	}

	/**
	 * Write a copy of the file `facts` as `oracle`'s facts under `key`, the dump first and the record naming its md5 after, each
	 * staged under this process's name and renamed: a reader meets each file old or new and whole, and a record beside another
	 * run's dump misses. The file is hashed and copied a chunk at a time, never read whole. Facts that name the checkout at
	 * `base` where no mark can stand for it (`CheckoutRoot`) are kept for that checkout alone.
	 */
	private static function write(oracle: OracleConfig, key: OracleSlotKey, base: String, facts: String, ridden: TypedFactsRidden): Void {
		try {
			final dump: String = TempScratch.slot(stem(oracle), '.jsonl.staged');
			File.copy(facts, dump);
			final text: String = haxe.Json.stringify(recordOf(dump, ridden)); // noqa: avoid-haxe-json
			final checkout: CheckoutRoot = new CheckoutRoot(base);
			final lifted: Null<String> = key.data == null || checkout.namedIn(dump) ? null : checkout.lift(text);
			final kept: OracleSlotKey = lifted == null ? { bound: key.bound, sources: key.sources, data: null } : key;
			final staged: String = TempScratch.slot(stem(oracle), '.staged');
			File.saveContent(staged, lifted ?? text);
			final stored: OracleSlots = slots(oracle);
			final place: String = stored.place(kept);
			sys.FileSystem.rename(dump, OracleSlots.payloadOf(place));
			sys.FileSystem.rename(staged, OracleSlots.recordOf(place));
			stored.settle(kept);
		} catch (exception: Exception) { // noqa: swallowed-exception
			// a record that cannot be written costs the next run a compile, never this run its answer
		}
	}

	/** The record of the facts `dump` holds, in the schema's key order, with no held null: the engine's writer spells it as is. */
	private static function recordOf(dump: String, ridden: TypedFactsRidden): TypedFactsRecord {
		final run: ProcessRun = ridden.verbose;
		final read: FileInput = File.read(dump, true);
		final digest: String = ContentHash.md5Input(read);
		read.close();
		return {
			facts: digest,
			verbose: {
				status: run.status ?? -1,
				out: run.out,
				err: run.err,
				failure: run.failure,
				overflowed: run.overflowed
			},
			configuration: ReachBuildsCache.recordOf(ridden.configuration)
		};
	}
	#end

}
