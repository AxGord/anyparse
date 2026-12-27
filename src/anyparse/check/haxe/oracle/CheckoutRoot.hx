package anyparse.check.haxe.oracle;

import anyparse.core.FileLines;
import anyparse.query.FileIdentity;
import anyparse.util.Compare;

/**
 * The one answer to "how is a path or a text that names a checkout's files kept for another checkout of the same content":
 * a path under the root is spelled without it, and a text carries a mark where it named the root, which the checkout that
 * reads it replaces with its own.
 */
@:nullSafety(Strict) final class CheckoutRoot {

	/** What stands for the root's directory in a kept text. */
	private static final MARK: String = '<<apq:checkout>>/';

	/** The root as its caller and as the file system spell it, the longer first: one may end with the other. */
	private final _spellings: Array<String>;

	private final _real: String;

	public function new(root: String) {
		_real = FileIdentity.realPath(root);
		_spellings = FileIdentity.spellings(root);
		_spellings.sort(Compare.desc(spelling -> spelling.length));
	}

	/** `path` without the root's directory when it lies under it, else as it stands. */
	public function relative(path: String): String {
		for (spelling in _spellings) {
			final prefix: String = OracleCoverage.directoryPrefix(spelling);
			if (path.startsWith(prefix)) return path.substr(prefix.length);
		}
		return path;
	}

	/** `text` with the mark for each path under the root, or null when it would still name the root some other way. */
	public function lift(text: String): Null<String> {
		if (text.contains(MARK)) return null;
		var lifted: String = text;
		for (spelling in _spellings) lifted = lifted.replace(OracleCoverage.directoryPrefix(spelling), MARK);
		return names(lifted) ? null : lifted;
	}

	/** The text `lift` kept, naming this checkout. */
	public function lower(text: String): String {
		return text.replace(MARK, OracleCoverage.directoryPrefix(_real));
	}

	#if (sys || nodejs)
	/**
	 * Whether the JSON Lines file at `path` names the root anywhere; true as well when it cannot be read, and for a root JSON
	 * would spell with an escape.
	 */
	public function namedIn(path: String): Bool {
		final escaped: Bool = _spellings.exists(spelling -> haxe.Json.stringify(spelling) != '"$spelling"'); // noqa: avoid-haxe-json
		final lines: Null<FileLines> = escaped ? null : try FileLines.open(path) catch (exception: haxe.Exception) null;
		if (lines == null) return true;
		var named: Bool = false;
		while (!named && lines.hasNext()) named = names(lines.next());
		lines.close();
		return named;
	}
	#end

	private function names(text: String): Bool {
		return _spellings.exists(spelling -> text.contains(spelling));
	}

}
