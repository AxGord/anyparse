package anyparse.query;

#if (sys || nodejs)
import anyparse.core.FileLines;
#end

/** Where a facts dump's lines come from: a reading of them from the first, and the release of what holds them. */
private typedef LineSource = { final lines: () -> Iterator<String>; final close: () -> Void; }

/**
 * The JSON Lines text of one facts dump (`FactsDump`): a string, or a file read a line at a time (`FileLines`) so a dump
 * of any size is read with never its whole text in memory. Its lines can be read more than once, each time from the first.
 */
abstract DumpText(LineSource) {

	private inline function new(source: LineSource) {
		this = source;
	}

	/** Every line, from the first. */
	public inline function lines(): Iterator<String> {
		return this.lines();
	}

	/** Release what holds the lines: the file a dump read from one is closed. */
	public inline function close(): Void {
		this.close();
	}

	@:from
	public static function ofString(text: String): DumpText {
		return new DumpText({ lines: () -> text.split('\n').iterator(), close: () -> {} });
	}

	#if (sys || nodejs)
	/** The lines of an open file; `close` closes it. */
	@:from
	public static function ofFile(file: FileLines): DumpText {
		return new DumpText({
			lines: () -> {
				file.rewind();
				return file;
			},
			close: file.close
		});
	}
	#end

}
