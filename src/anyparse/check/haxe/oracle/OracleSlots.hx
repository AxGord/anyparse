package anyparse.check.haxe.oracle;

import anyparse.core.TempScratch;
import anyparse.util.Compare;
import haxe.Exception;
import haxe.io.Path;

/**
 * What a stored answer about one compile input is found by: `bound` names the checkout and the configuration that ask, `sources` the
 * content the compiler is known to read, `data` the files beside it that a macro may read, null when they could not be compared.
 */
typedef OracleSlotKey = { final bound: String; final sources: String; final data: Null<String>; }

/**
 * The one answer to "where is the stored answer to this compile input, taken here or in another checkout of the same
 * content": a directory under the OS temp root with one entry per answer, named by its sources and its data, so no checkout
 * waits for another. An entry is a stem; its owner writes the files `<stem>.json` and, beside it and before it,
 * `<stem>.jsonl`, each staged and renamed. The entries used longest ago go once there are more than `keep`.
 *
 * Whose data differ, an entry answers only the checkout whose LAST answer for the configuration it was, stored or read, and only
 * for the same sources. An earlier one may be of data that changed since, while another state of the checkout was compiled.
 */
@:nullSafety(Strict) final class OracleSlots {

	/** The end of an entry's name when only its own checkout may read it. */
	private static final UNSHARED: String = '-unshared';

	private static final RECORD: String = '.json';
	private static final PAYLOAD: String = '.jsonl';

	/** The file `<bound>.last` holds the name of the last answer that checkout had for that configuration. */
	private static final LAST: String = '.last';

	private final _dir: String;
	private final _keep: Int;

	public function new(name: String, keep: Int) {
		_dir = #if (sys || nodejs) Path.join([TempScratch.root(), name]) #else name #end;
		_keep = keep;
	}

	/**
	 * The stem of the entry that answers `key`, marked used now and as the last answer of its checkout: the one any checkout left for
	 * the same sources and data, else the last one this checkout had, when that was for the same sources. Null when there is none.
	 * `moved` is told when that was not its last answer before: what else is kept of the state it compiled last is of another one.
	 */
	public function find(key: OracleSlotKey, moved: () -> Void): Null<String> {
		final last: Null<String> = lastOf(key.bound);
		final candidates: Array<Null<String>> = [key.data == null ? null : nameOf(key), last];
		final name: Null<String> = candidates.find(name -> name != null && name.startsWith('${key.sources}-') && holds(name));
		if (name == null) return null;
		if (name != last) moved();
		remember(key.bound, name);
		final stem: String = Path.join([_dir, name]);
		#if nodejs
		try js.node.Fs.utimesSync(stem + RECORD, Date.now(), Date.now()) catch (exception: Exception) { // noqa: swallowed-exception
			// an entry not marked used is dropped sooner, and costs a later run a compile
		}
		#end
		return stem;
	}

	/** The stem the answer to `key` is written under, its directory made. */
	public function place(key: OracleSlotKey): String {
		#if (sys || nodejs)
		try sys.FileSystem.createDirectory(_dir) catch (exception: Exception) { // noqa: swallowed-exception
			// the write that follows fails and stores nothing
		}
		#end
		return Path.join([_dir, nameOf(key)]);
	}

	/**
	 * Once the entry of `key` is written: it is the last answer of its checkout, and what was used longest ago past `keep` goes, with
	 * every note of a last answer that is no longer there.
	 */
	public function settle(key: OracleSlotKey): Void {
		final own: String = nameOf(key);
		remember(key.bound, own);
		final aged: Array<{ name: String, used: Float }> = [];
		for (name in stems(RECORD).concat(stems(PAYLOAD))) if (name != own && !aged.exists(entry -> entry.name == name))
			aged.push({ name: name, used: usedAt(name) });
		aged.sort((a, b) -> Compare.compareFloat(b.used, a.used));
		final gone: Array<{ name: String, used: Float }> = aged.slice(_keep - 1);
		for (entry in gone) drop(entry.name);
		if (gone.length > 0) for (bound in stems(LAST)) if (!holds(lastOf(bound) ?? '')) remove(bound + LAST);
	}

	/**
	 * Forget the last answer of every asker whose `bound` begins with `prefix`: only an entry of its very sources and data answers it
	 * then, and one no other checkout may read goes, since nothing finds it any more.
	 */
	public function forget(prefix: String): Void {
		for (bound in stems(LAST)) if (bound.startsWith(prefix)) {
			final last: Null<String> = lastOf(bound);
			if (last != null && !shared(last)) drop(last);
			remove(bound + LAST);
		}
	}

	/** The names in the directory that carry `extension`, without it. */
	private function stems(extension: String): Array<String> {
		#if (sys || nodejs)
		final names: Array<String> = try sys.FileSystem.readDirectory(_dir) catch (exception: Exception) [];
		return [ for (name in names) if (name.endsWith(extension)) name.substr(0, name.length - extension.length) ];
		#else
		return [];
		#end
	}

	/** When the entry `name` was last used, 0 when another process has dropped it. */
	private function usedAt(name: String): Float {
		#if (sys || nodejs)
		for (extension in [RECORD, PAYLOAD]) {
			final used: Null<Float> = try
				sys.FileSystem.stat(Path.join([_dir, name + extension])).mtime.getTime()
			catch (exception: Exception)
				null;
			if (used != null) return used;
		}
		#end
		return 0;
	}

	private function drop(name: String): Void {
		for (extension in [RECORD, PAYLOAD]) remove(name + extension);
	}

	/** Whether the entry `name` stands. */
	private function holds(name: String): Bool {
		return #if (sys || nodejs) sys.FileSystem.exists(Path.join([_dir, name + RECORD])) #else false #end;
	}

	/** The name of the last answer noted for `bound`, null when there is none. */
	private function lastOf(bound: String): Null<String> {
		#if (sys || nodejs)
		final note: String = Path.join([_dir, bound + LAST]);
		return try sys.io.File.getContent(note) catch (exception: Exception) null;
		#else
		return null;
		#end
	}

	/** Note the entry `name` as the last answer of `bound`; the one before it goes when no other checkout may read it. */
	private function remember(bound: String, name: String): Void {
		#if (sys || nodejs)
		final last: Null<String> = lastOf(bound);
		if (last == name) return;
		final staged: String = TempScratch.slot('apq-oracle-last', '.staged');
		try {
			sys.io.File.saveContent(staged, name);
			sys.FileSystem.rename(staged, Path.join([_dir, bound + LAST]));
			if (last != null && !shared(last)) drop(last);
		} catch (exception: Exception) { // noqa: swallowed-exception
			// the older note would answer for a state the checkout has left since
			remove(bound + LAST);
		}
		#end
	}

	/** Delete the file `file` of the directory, which another process may have done first. */
	private function remove(file: String): Void {
		#if (sys || nodejs)
		try sys.FileSystem.deleteFile(Path.join([_dir, file])) catch (exception: Exception) { // noqa: swallowed-exception
			// the entry has no such file, or another process dropped it first
		}
		#end
	}

	/** The file that holds the record of the entry `stem`. */
	public static inline function recordOf(stem: String): String {
		return stem + RECORD;
	}

	/** The file that holds what the record of the entry `stem` names, for an owner that keeps one beside it. */
	public static inline function payloadOf(stem: String): String {
		return stem + PAYLOAD;
	}

	/** Whether the entry `stem` was written for any checkout of its content, so its texts name the root by its mark (`CheckoutRoot`). */
	public static function shared(stem: String): Bool {
		return !stem.endsWith(UNSHARED);
	}

	private static function nameOf(key: OracleSlotKey): String {
		return '${key.sources}-${key.data ?? key.bound + UNSHARED}';
	}

}
