package dev;

import anyparse.grammar.json.JsonNative;
import anyparse.query.PackageDocumentCarry;
import anyparse.query.PackageDocuments;
import anyparse.query.QueryNode;
import anyparse.query.RegistryFiles;
import anyparse.query.format.json.ArmRecordText;
import dev.MutantSite.MutantAddress;
import devkit.Args;
import haxe.Exception;
import haxe.ds.Either;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/** One accepted survivor: the document it is kept in and what that record says. */
typedef MutantEntry = { final document: String; final position: Int; final record: MutantRecord; };

/** What one run of the command answered: its exit code and the text it prints. */
typedef MutantRun = { final code: Int; final out: String; };

/**
 * `dev mutant-accept <Type>#<member>@<Kind>:<index> --operator <name> --reason <text>` — the only writer of the mutant
 * ledger (`test/testkit/mutants`, one document per package like the arm registry): the one answer to "which survivors of a
 * mutation has a reviewer accepted, and does each acceptance still describe the code". A record holds the member, the
 * operator, the site and the structural hash of the node the mutant changed (`MutantSite`), and the reason the survivor
 * is harmless. The record is appended, never typed; the hash is read from the tree, so an edit of the node retires it.
 * `--list` prints the accepted survivors by package; `--verify` prints every record whose member is gone or whose site
 * no longer hashes as recorded and exits 1 (the suite reads the same answer, `complaints`).
 */
@:nullSafety(Strict) final class MutantLedger {

	/** The fewest words a reason may have: one that says why a mutant is equivalent or defensive needs more than a label. */
	public static inline final MIN_REASON_WORDS: Int = 6;

	public static final USAGE: String = 'usage: dev mutant-accept <Type>#<member>@<Kind>:<index> --operator <name> --reason <text> ['
		+ '--repo <dir>] | --list | --verify [--repo <dir>] | --drop <Type>#<member>@<Kind>:<index> --operator <name> [--repo <dir>]';

	/** The ledger, from the tree's root: one document per package, named after it. */
	public static final DIRECTORY: String = 'test/testkit/mutants';

	/** The key of the array that holds the records. */
	public static final ARRAY_NAME: String = 'mutants';

	public static function main(argv: Array<String>): Int {
		final done: MutantRun = run(argv);
		Sys.print(done.out);
		return done.code;
	}

	/**
	 * Appends the record of the survivor at `site` (an address `MutantSite.parse` reads) to the document of its type's package under
	 * `repo`; Right names the document. Left says why nothing was written: a site that names no node, an empty operator, a reason
	 * that does not say why, or a record the ledger already holds.
	 */
	public static function accept(repo: String, site: String, mutator: String, reason: String): Either<String, String> {
		final address: MutantAddress = switch MutantSite.parse(site) {
			case Left(message): return Left(message);
			case Right(found): found;
		}
		if (mutator.trim() == '') return Left('the operator is empty');
		final why: Null<String> = reasonComplaint(reason);
		if (why != null) return Left(why);
		final node: QueryNode = switch MutantSite.node(repo, address, []) {
			case Left(message): return Left(message);
			case Right(found): found;
		}
		final hash: String = MutantSite.hash(node);
		final taken: Null<MutantEntry> = read(repo).find(entry -> same(entry.record, address, mutator));
		if (taken != null) {
			if (taken.record.hash == hash) return Left('${MutantSite.spell(address)} with operator $mutator is already accepted');
			removeFrom(repo, taken);
		}
		final document: String = PackageDocuments.documentFor(address.type);
		final file: String = Path.join([repo, DIRECTORY, document]);
		final current: String = FileSystem.exists(file) ? File.getContent(file) : emptyDocument(document);
		final json: String = '{"type": ${JsonNative.quote(address.type)}, "member": ${JsonNative.quote(address.member)}, '
			+ '"operator": ${JsonNative.quote(mutator.trim())}, "site": ${JsonNative.quote(address.site)}, '
			+ '"hash": ${JsonNative.quote(hash)}, "reason": ${JsonNative.quote(reason.trim())}}';
		return switch ArmRecordText.append(current, json, ARRAY_NAME) {
			case Left(message): Left('$document $message');
			case Right(text):
				FileSystem.createDirectory(Path.directory(file));
				File.saveContent(file, text);
				Right(Path.join([DIRECTORY, document]));
		}
	}

	/** Every accepted survivor of the ledger under `repo`, in document order; a document that does not read is an exception. */
	public static function read(repo: String): Array<MutantEntry> {
		final entries: Array<MutantEntry> = [];
		for (file in RegistryFiles.of(Path.join([repo, DIRECTORY]))) {
			final document: String = Path.withoutDirectory(file);
			final cut: Null<RecordCut> = PackageDocumentCarry.cut(File.getContent(file), ARRAY_NAME);
			if (cut == null) throw new Exception('$document has no "$ARRAY_NAME" array');
			for (position => body in cut.records)
				entries.push({ document: document, position: position, record: MutantRecordParser.parse(body) });
		}
		return entries;
	}

	/** The accepted survivors of `entries` by package: the package, then one line per survivor and its reason beneath. */
	public static function listing(entries: Array<MutantEntry>): String {
		final out: StringBuf = new StringBuf();
		var shown: Null<String> = null;
		for (entry in entries) {
			if (entry.document != shown) {
				shown = entry.document;
				out.add('${PackageDocumentCarry.packageName(entry.document)}\n');
			}
			final record: MutantRecord = entry.record;
			out.add('  ${record.type}#${record.member}@${record.site}  ${record.mutator}\n    ${record.reason}\n');
		}
		return out.toString();
	}

	/**
	 * What is wrong with each record of the ledger under `repo`: a record kept in the wrong document, one whose member or site is
	 * gone, one whose node no longer hashes as recorded, an empty reason. Empty when the ledger describes the code.
	 */
	public static function complaints(repo: String): Array<String> {
		final out: Array<String> = [];
		final parsed: Map<String, QueryNode> = [];
		for (entry in read(repo)) {
			final record: MutantRecord = entry.record;
			final address: MutantAddress = { type: record.type, member: record.member, site: record.site };
			final label: String = '${MutantSite.spell(address)} (${record.mutator})';
			final misplaced: Null<String> = PackageDocuments.misplacement(entry.document, record.type);
			if (misplaced != null) out.push('${entry.document}: $label $misplaced');
			final why: Null<String> = reasonComplaint(record.reason);
			if (why != null) out.push('${entry.document}: $label — $why');
			switch MutantSite.node(repo, address, parsed) {
				case Left(message):
					out.push(
						'${entry.document}: $label — $message; ${dropHint(record)}, then accept the survivor again where it lives now'
					);
				case Right(node):
					if (MutantSite.hash(node) != record.hash)
						out.push(
							'${entry.document}: $label — the site changed since it was accepted; accept it again with a reason that '
							+ 'holds for the new code (the record is replaced), or ${dropHint(record)}'
						);
			}
		}
		return out;
	}

	/** Why `reason` does not say enough, null when it does. */
	public static function reasonComplaint(reason: String): Null<String> {
		final words: Int = reason.split(' ').filter(word -> word.trim() != '').length;
		return words >= MIN_REASON_WORDS
			? null
			: 'the reason has $words word(s); say why the mutant behaves like the original on every input, or which input no caller '
				+ 'passes (at least $MIN_REASON_WORDS words)';
	}

	/** What the command line `argv` does and answers; a malformed line throws `UsageError`. */
	public static function run(argv: Array<String>): MutantRun {
		final args: Args = new Args(argv);
		final repo: String = Repo.resolve(args.option('--repo'));
		if (args.flag('--list')) {
			args.done();
			return { code: 0, out: listing(read(repo)) };
		}
		if (args.flag('--verify')) {
			args.done();
			final found: Array<String> = complaints(repo);
			return { code: found.length == 0 ? 0 : 1, out: found.map(complaint -> '$complaint\n').join('') };
		}
		final drop: Bool = args.flag('--drop');
		final mutator: Null<String> = args.option('--operator');
		final reason: Null<String> = args.option('--reason');
		final site: String = args.positionals(['<site>'])[0];
		if (mutator == null) throw new UsageError('missing --operator <name>');
		if (drop && reason != null) throw new UsageError('--drop takes no --reason');
		if (!drop && reason == null) throw new UsageError('missing --reason <text>');
		return drop
			? outcome(forget(repo, site, mutator), 'dropped from')
			: outcome(accept(repo, site, mutator, reason ?? ''), 'recorded in');
	}

	/**
	 * The record of `mutator`'s mutant at `site` removed from its document
	 * under `repo`; Right names the document, Left says there is no such record.
	 */
	public static function forget(repo: String, site: String, mutator: String): Either<String, String> {
		final address: MutantAddress = switch MutantSite.parse(site) {
			case Left(message): return Left(message);
			case Right(found): found;
		}
		final entry: Null<MutantEntry> = read(repo).find(candidate -> same(candidate.record, address, mutator));
		if (entry == null) return Left('${MutantSite.spell(address)} with operator $mutator is not in the ledger');
		removeFrom(repo, entry);
		return Right(Path.join([DIRECTORY, entry.document]));
	}

	/** Whether one of `entries` accepts the survivor `mutator` makes at `address`. */
	public static function accepts(entries: Array<MutantEntry>, address: MutantAddress, mutator: String): Bool {
		return entries.exists(entry -> same(entry.record, address, mutator));
	}

	/** Whether `record` is the acceptance of `operator`'s mutant at `address`. */
	private static function same(record: MutantRecord, address: MutantAddress, mutator: String): Bool {
		return record.type == address.type && record.member == address.member && record.site == address.site
			&& record.mutator == mutator.trim();
	}

	/** A document of the ledger that holds no record yet, with the comment every document opens with. */
	private static function emptyDocument(document: String): String {
		return '{\n\t"$$comment": [\n\t\t"Accepted mutant survivors of package ${PackageDocumentCarry.packageName(document)}'
			+ '. Written by dev mutant-accept; format and rules: docs/testing.md, Declared arms."\n\t],\n\t"$ARRAY_NAME": [\n\t]\n}\n';
	}

	/** The document of `entry` with its record taken out and every other record, gap and line kept byte for byte. */
	private static function removeFrom(repo: String, entry: MutantEntry): Void {
		final file: String = Path.join([repo, DIRECTORY, entry.document]);
		final cut: Null<RecordCut> = PackageDocumentCarry.cut(File.getContent(file), ARRAY_NAME);
		if (cut == null) throw new Exception('${entry.document} has no "$ARRAY_NAME" array');
		cut.records.splice(entry.position, 1);
		File.saveContent(file, (cut.records.length == 0 ? cut.prefix.rtrim() : cut.prefix + cut.records.join(cut.gap)) + cut.suffix);
	}

	/** The answer of a command that wrote to `document` as `verb` says, or the refusal. */
	private static function outcome(result: Either<String, String>, verb: String): MutantRun {
		return switch result {
			case Left(message): { code: 1, out: 'refused: $message\n' };
			case Right(document): { code: 0, out: '$verb $document\n' };
		}
	}

	/** The command that removes `record` from the ledger. */
	private static function dropHint(record: MutantRecord): String {
		return 'drop it with `dev mutant-accept --drop ${record.type}#${record.member}@${record.site} --operator ${record.mutator}`';
	}

}
