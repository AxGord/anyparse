package anyparse.core;

#if (sys || nodejs)
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.io.Eof;
import sys.io.FileInput;

/**
 * The one answer to "what are the lines of a file, with never its whole text in memory": an open file read a chunk at a
 * time and handed out a line at a time, as `text.split('\n')` would cut it but with no empty line after a final newline.
 * It can be read again from its start (`rewind`) and hashed (`md5`) through the same open file, so a file another process
 * replaces by a rename in between is never half one and half the other. `close` it when done.
 */
@:nullSafety(Strict) final class FileLines {

	/** The bytes read from the file at a time. */
	private static inline final CHUNK: Int = 1 << 20;

	private static inline final NEWLINE: Int = 10;

	private final _chunk: Bytes = Bytes.alloc(CHUNK);
	private final _input: FileInput;

	#if nodejs
	/** `_chunk` seen as a node buffer, for its native search and decoding. */
	private final _view: js.node.Buffer;
	#end

	/** The first byte of `_chunk` no line has taken yet. */
	private var _from: Int = 0;

	/** The end of the bytes `_chunk` holds. */
	private var _to: Int = 0;

	/** The line `hasNext` read ahead. */
	private var _ahead: Null<String> = null;

	private function new(input: FileInput) {
		_input = input;
		#if nodejs
		_view = js.node.Buffer.hxFromBytes(_chunk);
		#end
	}

	public inline function close(): Void {
		_input.close();
	}

	public function hasNext(): Bool {
		if (_ahead == null) _ahead = readLine();
		return _ahead != null;
	}

	public function next(): String {
		final line: Null<String> = _ahead ?? readLine();
		_ahead = null;
		return line ?? '';
	}

	/** Back to the first line. */
	public function rewind(): Void {
		_input.seek(0, SeekBegin);
		_from = 0;
		_to = 0;
		_ahead = null;
	}

	/** The md5 of the whole file (`ContentHash.md5Input`), read through this open file; the next line is then the first. */
	public function md5(): String {
		_input.seek(0, SeekBegin);
		final digest: String = ContentHash.md5Input(_input);
		rewind();
		return digest;
	}

	/** The next line, or null past the last. */
	private function readLine(): Null<String> {
		var carry: Null<BytesBuffer> = null;
		while (true) {
			final end: Int = newline();
			if (end >= 0) {
				final from: Int = _from;
				_from = end + 1;
				if (carry == null) return decode(_chunk, from, end - from);
				carry.addBytes(_chunk, from, end - from);
				final line: Bytes = carry.getBytes();
				return decode(line, 0, line.length);
			}
			if (_to > _from) {
				final into: BytesBuffer = carry ?? new BytesBuffer();
				into.addBytes(_chunk, _from, _to - _from);
				carry = into;
			}
			_from = 0;
			_to = try _input.readBytes(_chunk, 0, CHUNK) catch (exception: Eof) 0;
			if (_to != 0) continue;
			if (carry == null) return null;
			final last: Bytes = carry.getBytes();
			return decode(last, 0, last.length);
		}
	}

	/** The offset of the next newline among the bytes `_chunk` holds, or -1. */
	private function newline(): Int {
		#if nodejs
		final at: Int = _view.indexOf(NEWLINE, _from);
		return at >= 0 && at < _to ? at : -1;
		#else
		for (i in _from ... _to) if (_chunk.get(i) == NEWLINE) return i;
		return -1;
		#end
	}

	/** The lines of the file at `path`; throws when it cannot be opened. */
	public static function open(path: String): FileLines {
		return new FileLines(sys.io.File.read(path, true));
	}

	/** The UTF-8 text of `length` bytes of `bytes` from `from`. */
	private static function decode(bytes: Bytes, from: Int, length: Int): String {
		return #if nodejs js.node.Buffer.hxFromBytes(bytes).toString('utf8', from, from + length) #else bytes.getString(from, length) #end;
	}

}
#end
