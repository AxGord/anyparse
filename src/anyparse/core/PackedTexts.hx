package anyparse.core;

#if nodejs
import js.node.Buffer;
import js.node.Zlib;
#end

/** Where one text of a `PackedTexts` lies: its block, and its characters there. */
typedef PackedText = { final block: Int; final from: Int; final length: Int; }

/** A sealed block: on node its characters deflated, two bytes each when one of them is `wide`; elsewhere its text. */
private typedef PackedBlock = #if nodejs { final wide: Bool; final bytes: Buffer; } #else String #end;

/** A block read back, kept for the next text of it. */
private typedef ReadBlock = { final block: Int; final text: String; }

/**
 * The one answer to "how are many texts kept when each is read late, seldom or never": appended to blocks that are packed
 * as they fill, outside the live heap on node, and read back a block at a time. A text it hands out holds the text of its
 * whole block, so it is for reading, not for keeping.
 */
@:nullSafety(Strict) final class PackedTexts {

	/** The characters a block takes before it is packed: more pack tighter, fewer cost less to read one text of. */
	private static inline final BLOCK: Int = 1 << 14;

	/** How many blocks stay read back: neighbouring texts of a few places are asked for in turn. */
	private static inline final KEPT: Int = 16;

	#if nodejs
	/** A character one byte cannot hold. */
	private static final WIDE: EReg = ~/[^\x00-\xff]/;
	#end

	private final _blocks: Array<PackedBlock> = [];

	/** The blocks last read back, each at its index modulo `KEPT`. */
	private final _read: Array<Null<ReadBlock>> = [];

	/** The block still being filled: its index is the number of sealed ones. */
	private var _open: String = '';

	public function new() {}

	/** Keep `text`; the answer is what reads it back. */
	public function add(text: String): PackedText {
		final at: PackedText = { block: _blocks.length, from: _open.length, length: text.length };
		_open += text;
		if (_open.length >= BLOCK) {
			_blocks.push(pack(_open));
			_open = '';
		}
		return at;
	}

	/** The text `add` answered `at` for. */
	public function text(at: PackedText): String {
		return blockText(at.block).substr(at.from, at.length);
	}

	/** Whether the text at `at` is `text`; one of another length is told apart without reading its block. */
	public function spells(at: PackedText, text: String): Bool {
		return at.length == text.length && this.text(at) == text;
	}

	private function blockText(block: Int): String {
		if (block == _blocks.length) return _open;
		final slot: Int = block % KEPT;
		final kept: Null<ReadBlock> = _read[slot];
		if (kept != null && kept.block == block) return kept.text;
		final text: String = unpack(_blocks[block]);
		_read[slot] = { block: block, text: text };
		return text;
	}

	private static function pack(text: String): PackedBlock {
		#if nodejs
		final wide: Bool = WIDE.match(text);
		final deflated: Buffer = Zlib.deflateRawSync(Buffer.from(text, wide ? 'utf16le' : 'latin1'), { level: 1 });
		// a copy: what zlib answers is a view of its whole output chunk, however few bytes it filled; outside node's buffer pool,
		// whose slab a small copy would keep whole
		final bytes: Buffer = Buffer.allocUnsafeSlow(deflated.length);
		deflated.copy(bytes);
		return { wide: wide, bytes: bytes };
		#else
		return text;
		#end
	}

	private static function unpack(block: PackedBlock): String {
		return #if nodejs Zlib.inflateRawSync(block.bytes).toString(block.wide ? 'utf16le' : 'latin1') #else block #end;
	}

}
