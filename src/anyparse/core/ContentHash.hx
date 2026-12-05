package anyparse.core;

/**
 * The one answer to "what is the md5 of this content": a lowercase hex digest, through node's native digest where the
 * target has one and the portable `haxe.crypto.Md5` elsewhere, so a text and the bytes it encodes to hash alike.
 */
@:nullSafety(Strict) final class ContentHash {

	/** The bytes `md5Input` reads at a time. */
	private static inline final CHUNK: Int = 1 << 20;

	/**
	 * md5 of `data`. Node's native digest is orders of magnitude faster than the pure-Haxe
	 * implementation, and that difference is what keeps hashing every source from dominating
	 * the very typecheck this cache exists to avoid.
	 */
	public static function md5(data: String): String {
		return #if nodejs js.node.Crypto.createHash('md5').update(data, 'utf8').digest('hex') #else haxe.crypto.Md5.encode(data) #end;
	}

	/**
	 * md5 of `bytes` as they are, with no text decoding in between — the digest of a file's content.
	 */
	public static function md5Bytes(bytes: haxe.io.Bytes): String {
		return #if nodejs js.node.Crypto.createHash('md5')
			.update(js.node.Buffer.hxFromBytes(bytes))
			.digest('hex') #else haxe.crypto.Md5.make(bytes).toHex() #end;
	}

	/**
	 * md5 of everything `input` holds from where it stands to its end, read a chunk at a time where the target hashes
	 * incrementally, so a large file is never one value in memory.
	 */
	public static function md5Input(input: haxe.io.Input): String {
		#if nodejs
		final hash: js.node.crypto.Hash = js.node.Crypto.createHash('md5');
		final chunk: haxe.io.Bytes = haxe.io.Bytes.alloc(CHUNK);
		final view: js.node.Buffer = js.node.Buffer.hxFromBytes(chunk);
		while (true) {
			final read: Int = try input.readBytes(chunk, 0, CHUNK) catch (exception: haxe.io.Eof) 0;
			if (read == 0) break;
			hash.update(view.subarray(0, read));
		}
		return hash.digest('hex');
		#else
		return haxe.crypto.Md5.make(input.readAll()).toHex();
		#end
	}

}
