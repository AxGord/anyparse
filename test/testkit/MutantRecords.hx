package testkit;

import anyparse.query.PackageDocuments;
import anyparse.query.RegistryFiles;
import haxe.Exception;
import haxe.Json;
import haxe.io.Path;
#if (sys || nodejs)
import sys.io.File;
#end

/** One accepted mutant survivor, as `test/testkit/mutants/<package>.json` spells it. */
typedef AcceptedMutant = {

	/** Dotted path of the type whose member the mutant cut. */
	final type: String;

	/** The member. */
	final member: String;

	/** The mutation operator that made the mutant, as the accepting command was given it. */
	final mutator: String;

	/** `<Kind>:<index>`: the node of the member the mutant changed. */
	final site: String;

	/** The structural hash of that node when the survivor was accepted. */
	final hash: String;

	/** Why the survivor is harmless. */
	final reason: String;

};

/** Everything one read of the mutant ledger found; `errors` is every complaint, so a ledger with three defects names three. */
typedef MutantTable = { final records: Array<AcceptedMutant>; final errors: Array<String>; };

/**
 * `test/testkit/mutants/*.json` read as data — the one answer, for the build macro, to "which mutant survivors are accepted":
 * `testkit.TestDiscovery` asks it whether each accepted member still exists. A missing directory is an empty ledger. The writer
 * is `dev mutant-accept` (`dev.MutantLedger`), which also checks the site hashes: macro code cannot call a generated parser, so
 * this reader holds the shape and nothing else.
 */
@:nullSafety(Strict) final class MutantRecords {

	/** The ledger, from the tree's root. */
	public static final DIRECTORY: String = 'mutants';

	/** The define that names a ledger directory in place of the tree's own, so a build can be shown to refuse a bad record. */
	public static final DIRECTORY_DEFINE: String = 'anyparse_mutants_dir';

	/** The key of the array that holds the records. */
	private static final ARRAY_KEY: String = 'mutants';

	/** The keys a record spells, all of them required. */
	private static final KEYS: Array<String> = ['type', 'member', 'operator', 'site', 'hash', 'reason'];

	/** The records of the ledger directory `path`; a document that is not a ledger document is an error, naming it. */
	public static function parseDirectory(path: String): MutantTable {
		final records: Array<AcceptedMutant> = [];
		final errors: Array<String> = [];
		#if (sys || nodejs)
		for (file in RegistryFiles.of(path)) {
			final document: String = Path.withoutDirectory(file);
			final table: MutantTable = parse(File.getContent(file));
			for (error in table.errors) errors.push('$document: $error');
			for (record in table.records) {
				final complaint: Null<String> = PackageDocuments.misplacement(document, record.type);
				if (complaint != null) errors.push('$document: ${record.type}#${record.member}@${record.site} $complaint');
				records.push(record);
			}
		}
		#end
		return { records: records, errors: errors };
	}

	/** The records of one ledger document. */
	public static function parse(source: String): MutantTable {
		final records: Array<AcceptedMutant> = [];
		final errors: Array<String> = [];
		var root: Null<Any> = null; // noqa: avoid-any
		try {
			// read by the test build's macro (`TestDiscovery`), and macro code cannot call a generated parser
			root = Json.parse(source); // noqa: avoid-haxe-json
		} catch (exception: Exception) {
			errors.push('the ledger is not valid JSON: ${exception.message}');
			return { records: records, errors: errors };
		}
		final rows: Any = Reflect.field(root, ARRAY_KEY); // noqa: avoid-any
		if (!(rows is Array)) {
			errors.push('the ledger needs a top-level "$ARRAY_KEY" array');
			return { records: records, errors: errors };
		}
		final entries: Array<Any> = rows; // noqa: avoid-any
		for (index => entry in entries) {
			final missing: Array<String> = KEYS.filter(key -> text(entry, key) == '');
			if (missing.length > 0) {
				errors.push('$ARRAY_KEY[$index] has no non-empty ${missing.map(key -> '"$key"').join(', ')}');
				continue;
			}
			records.push({
				type: text(entry, 'type'),
				member: text(entry, 'member'),
				mutator: text(entry, 'operator'),
				site: text(entry, 'site'),
				hash: text(entry, 'hash'),
				reason: text(entry, 'reason')
			});
		}
		return { records: records, errors: errors };
	}

	/** The string a record holds under `key`, `''` when it holds none. */
	private static function text(entry: Any, key: String): String { // noqa: avoid-any
		final value: Null<Any> = entry == null ? null : Reflect.field(entry, key); // noqa: avoid-any
		return value is String ? (value: String) : '';
	}

}
