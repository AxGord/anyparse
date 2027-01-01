package unit.check;

/**
 * A fixture build that counts its own compiles, whichever class spawned them: `SOURCE` is a `Counter.hx` whose init
 * macro appends a line to `compiles.log` in the compile's directory, `MACRO` is the hxml line that runs it, and `count`
 * reads the tally back.
 */
@:nullSafety(Strict) final class CompileCounter {

	/** The hxml line that runs the counting macro in every compile of the build. */
	public static inline final MACRO: String = '--macro Counter.hit()\n';

	/** `Counter.hx`: `hit` appends one line to `compiles.log`, the name it is given or `x`. */
	public static final SOURCE: String = 'class Counter {\n\tpublic static function hit(name = \'x\'):Void {\n'
		+ '\t\tfinal out = sys.io.File.append(\'compiles.log\', false);\n\t\tout.writeString(name + \'\\n\');\n\t\tout.close();\n\t}\n}\n';

	/** How many compiles of the builds in `dir` ran, or of the one whose `macroOf` bears `name`. */
	public static function count(dir: String, ?name: String): Int {
		#if (sys || nodejs)
		final log: String = '$dir/compiles.log';
		if (!sys.FileSystem.exists(log)) return 0;
		final hits: Array<String> = sys.io.File.getContent(log).split('\n').filter(line -> line != '');
		return name == null ? hits.length : hits.filter(line -> line == name).length;
		#else
		return 0;
		#end
	}

	/** `MACRO` for one build of several that share a directory: its compiles are tallied under `name`. */
	public static function macroOf(name: String): String {
		return '--macro Counter.hit("$name")\n';
	}

}
