package anyparse.check.config;

import anyparse.check.LintDocuments;
import anyparse.grammar.json.JValue;
import haxe.io.Path;

/**
 * The one answer to "which steps does a declarative `generate` object declare": its keys read into `GenerateSteps`, or
 * null with a line in `drops` when the object cannot be one — a generation declared only in part is never run, since
 * the hxml it would leave behind could answer for a build nobody declared.
 */
@:nullSafety(Strict) final class GenerateStepsReader {

	/** The names `hosts` may hold: `Sys.systemName` of each system, in lower case. */
	public static final HOSTS: Array<String> = ['mac', 'linux', 'windows', 'bsd'];

	/** Every key a steps object may hold. */
	private static final KEYS: Array<String> = ['run', 'clean', 'keep', 'hosts', 'write', 'needs'];

	/** The `generate` object of entry `index` → its steps, or null after a line in `drops` saying why the entry is dropped. */
	public static function read(index: Int, fields: Array<JEntry>, drops: Array<String>): Null<GenerateSteps> {
		var run: Array<String> = [];
		final clean: Array<String> = [];
		final keep: Array<String> = [];
		final hosts: Array<String> = [];
		final write: Array<GenerateFile> = [];
		final needs: Array<GenerateNeed> = [];
		final problems: Array<String> = [];
		for (field in fields) {
			final key: String = field.key;
			final problem: Null<String> = switch [key, field.value] {
				case ['run', JArray(values)]:
					run = argv(values);
					run.length == 0 ? '"run" is not a non-empty array of strings' : null;
				case ['clean', JArray(values)]: paths(values, clean, key);
				case ['keep', JArray(values)]: strings(values, keep, key);
				case ['hosts', JArray(values)]: strings(values, hosts, key) ?? unknownHost(hosts);
				case ['write', JArray(values)]: files(values, write);
				case ['needs', JArray(values)]: prerequisites(values, needs);
				case _: KEYS.contains(key) ? '"$key" is not an array' : 'declares unknown key "$key"';
			};
			if (problem != null) problems.push(problem);
		}
		if (run.length == 0 && problems.length == 0) problems.push('names no "run"');
		if (keep.length > 0 && clean.length == 0) problems.push('"keep" prunes the "clean" directories, and it names none');
		if (problems.length == 0) return {
			run: run,
			clean: clean,
			keep: keep,
			write: write,
			hosts: hosts,
			needs: needs
		};
		drops.push('compilerOracle[$index] "generate" ${problems.join('; ')} — the entry is dropped');
		return null;
	}

	/** `values` as a program and its arguments: every value a string and at least one, else empty. */
	private static function argv(values: Array<JValue>): Array<String> {
		final out: Array<String> = [];
		LintDocuments.collectStrings(values, out);
		return out.length == values.length ? out : [];
	}

	/** Collects `values` into `out`, or says why `key` is no array of strings. */
	private static function strings(values: Array<JValue>, out: Array<String>, key: String): Null<String> {
		final before: Int = out.length;
		LintDocuments.collectStrings(values, out);
		return out.length - before == values.length ? null : '"$key" holds a value that is not a string';
	}

	/**
	 * Collects the paths of `values` into `out`, or says why one cannot be a path apq writes or deletes: each is relative
	 * to the config's directory and stays strictly inside it, so no step reaches above the project that declares it.
	 */
	private static function paths(values: Array<JValue>, out: Array<String>, key: String): Null<String> {
		final declared: Array<String> = [];
		final wrong: Null<String> = strings(values, declared, key);
		if (wrong != null) return wrong;
		for (path in declared) {
			if (!inside(path)) return '"$key" path "$path" does not lie inside the config\'s directory';
			out.push(path);
		}
		return null;
	}

	/** Whether `path` names something strictly inside the directory it is relative to. */
	private static function inside(path: String): Bool {
		if (Path.isAbsolute(path)) return false;
		final normal: String = Path.normalize(path);
		return normal != '' && normal != '.' && normal != '..' && !normal.startsWith('../');
	}

	/** Why a name of `hosts` is no system apq knows, or null. */
	private static function unknownHost(hosts: Array<String>): Null<String> {
		for (host in hosts) if (!HOSTS.contains(host)) return '"hosts" names "$host", which is none of ${HOSTS.join(', ')}';
		return null;
	}

	/** Collects the `{path, lines}` objects of `values` into `out`, or says why one is not such an object. */
	private static function files(values: Array<JValue>, out: Array<GenerateFile>): Null<String> {
		for (value in values) {
			var path: Null<String> = null;
			var lines: Null<Array<String>> = null;
			switch value {
				case JObject(entries):
					for (entry in entries) switch [entry.key, entry.value] {
						case ['path', JString(v)]: path = v;
						case ['lines', JArray(items)]:
							final held: Array<String> = [];
							if (strings(items, held, 'lines') == null)
								lines = held;
						case _: return '"write" holds an object with a key other than a string "path" and an array of strings "lines"';
					}
				case _:
			}
			if (path == null || lines == null) return '"write" holds a value that is not a {"path", "lines"} object';
			// re-bound: strict null-safety does not carry a narrowed local into a structure literal
			final at: String = path;
			final text: Array<String> = lines;
			if (!inside(at)) return '"write" path "$at" does not lie inside the config\'s directory';
			out.push({ path: at, lines: text });
		}
		return null;
	}

	/** Collects the `{what, run}` objects of `values` into `out`, or says why one is not such an object. */
	private static function prerequisites(values: Array<JValue>, out: Array<GenerateNeed>): Null<String> {
		for (value in values) {
			var what: Null<String> = null;
			var run: Array<String> = [];
			switch value {
				case JObject(entries):
					for (entry in entries) switch [entry.key, entry.value] {
						case ['what', JString(v)]: what = v;
						case ['run', JArray(items)]: run = argv(items);
						case _: return '"needs" holds an object with a key other than a string "what" and an array of strings "run"';
					}
				case _:
			}
			if (what == null || run.length == 0) return '"needs" holds a value that is not a {"what", "run"} object with a non-empty "run"';
			final lacking: String = what;
			out.push({ what: lacking, run: run });
		}
		return null;
	}

}
