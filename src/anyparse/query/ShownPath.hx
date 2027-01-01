package anyparse.query;

/**
 * The one answer to "how does a message name a file": from the working directory when the file lies under it, else by its
 * absolute path. One file reads the same whether the run was handed it or found it through a resolution root, which spells
 * it absolute.
 */
@:nullSafety(Strict) final class ShownPath {

	/** The name of the file at `path` in a message. */
	public static function of(path: String): String {
		#if (sys || nodejs)
		final absolute: String = FileIdentity.spelled(path);
		final here: String = '${FileIdentity.spelled(Sys.getCwd())}/';
		return absolute.startsWith(here) ? absolute.substr(here.length) : absolute;
		#else
		return path;
		#end
	}

}
