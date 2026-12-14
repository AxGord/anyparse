package anyparse.grammar.shell;

using StringTools;

import haxe.io.Bytes;

/** An ANSI-C escape retains its full spelling, including any numeric payload. */
@:re("\\\\(?:[0-7]{1,3}|x[0-9A-Fa-f]{1,2}|u[0-9A-Fa-f]{1,4}|U[0-9A-Fa-f]{1,8}|c[\\s\\S]|[\\s\\S]|$)") @:rawString @:nullSafety(Strict)
abstract ShellAnsiEscape(String) from String to String {

	private static inline final CONTROL_MASK: Int = 0x1f;
	private static inline final MAX_CODE_POINT: Int = 0x10ffff;
	private static inline final OCTAL_BASE: Int = 8;
	private static inline final BYTE_MASK: Int = 0xff;
	private static inline final DEL: Int = 0x7f;

	public function decode(): String {
		final byte: Null<Int> = byteValue();
		if (byte != null) return String.fromCharCode(byte);
		final payload: String = this.substr(2);
		return switch this.charAt(1) {
			case 'a': '\x07';
			case 'b': '\x08';
			case 'e', 'E': '\x1b';
			case 'f': '\x0c';
			case 'n': '\n';
			case 'r': '\r';
			case 't': '\t';
			case 'v': '\x0b';
			case '\\', "'", '"', '?': this.substr(1);
			case 'c' if (payload.length > 0): String.fromCharCode(payload == '?' ? DEL : payload.fastCodeAt(0) & CONTROL_MASK);
			case 'u', 'U' if (payload.length > 0):
				final code: Null<Int> = Std.parseInt('0x$payload');
				code == null || code < 0 || code > MAX_CODE_POINT ? this : String.fromCharCode(code);

			case _: this;
		};
	}

	private function byteValue(): Null<Int> {
		return switch this.charAt(1) {
			case 'x': Std.parseInt('0x${this.substr(2)}');
			case '0', '1', '2', '3', '4', '5', '6', '7':
				var code: Int = 0;
				for (index in 1...this.length) code = OCTAL_BASE * code + this.fastCodeAt(index) - '0'.code;
				code & BYTE_MASK;
			case _: null;
		};
	}

	/** Decodes adjacent non-ASCII byte escapes as UTF-8 while retaining the text view of unrepresentable bytes. */
	public static function decodeParts(items: Array<ShellAnsiPart>): String {
		final text: StringBuf = new StringBuf();
		final bytes: Array<Int> = [];
		function flushBytes(): Void {
			if (bytes.length == 0) return;
			final utf8: Bytes = Bytes.alloc(bytes.length);
			for (index => byte in bytes) utf8.set(index, byte);
			text.add(UnicodeString.validate(utf8, UTF8) ? utf8.toString() : bytes.map(String.fromCharCode).join(''));
			bytes.resize(0);
		}
		for (item in items) switch item {
			case Escaped(escape):
				final byte: Null<Int> = escape.byteValue();
				if (byte != null && byte > DEL) {
					bytes.push(byte);
				} else {
					flushBytes();
					text.add(escape.decode());
				}
			case Text(value):
				flushBytes();
				text.add((value: String));
		}
		flushBytes();
		return text.toString();
	}

}
