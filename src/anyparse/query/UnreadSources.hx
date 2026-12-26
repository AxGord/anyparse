package anyparse.query;

using Lambda;

/** A project source the run did not read that spells a name: its path from the project's root, and the name. */
typedef UnreadMention = { final file: String; final name: String; };

/** A project source the run did not read: its path from the project's root, and its text. */
typedef UnreadSource = { final file: String; final source: String; };

/**
 * The one answer to "does a project source this run did not read name this declaration": the sources of the project outside
 * both the lint scope and the resolution scope, asked by NAME over their raw text. A file that never spells the name can
 * neither override, write, extend nor read the declaration; one that spells it might, and nothing here tells the two apart, so
 * the answer is a reason to withhold an edit and never a proof that the edit breaks something.
 *
 * The sources are read on the first question and held for the run, which never writes them.
 */
@:nullSafety(Strict) final class UnreadSources {

	private final _files: () -> Array<UnreadSource>;

	public function new(read: () -> Array<UnreadSource>) {
		var files: Null<Array<UnreadSource>> = null;
		_files = () -> {
			final sources: Array<UnreadSource> = files ?? read();
			files = sources;
			return sources;
		};
	}

	/** The first of `names` an unread source spells as a whole word, with the first such source; null when none does. */
	public function naming(names: Array<String>): Null<UnreadMention> {
		for (name in names) {
			final spelling: Null<UnreadSource> = _files().find(entry -> RawSourceScan.mentionsWord(entry.source, name));
			if (spelling != null) return { file: spelling.file, name: name };
		}
		return null;
	}

}
