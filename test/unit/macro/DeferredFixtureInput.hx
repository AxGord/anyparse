package unit.macro;

import anyparse.runtime.Input;
import anyparse.runtime.StringInput;
import haxe.io.Bytes;

/** Runs another generated parse while this input's deferred declaration is pending. */
@:nullSafety(Strict) final class DeferredFixtureInput implements Input {

	public var entered(default, null): Bool = false;

	public var length(get, never): Int;

	private final _input: StringInput;
	private final _at: Int;
	private final _during: () -> Void;

	public function new(input: String, at: Int, during: () -> Void) {
		_input = new StringInput(input);
		_at = at;
		_during = during;
	}

	private inline function get_length(): Int return _input.length;

	public function charCodeAt(pos: Int): Int return _input.charCodeAt(pos);

	public function substring(from: Int, to: Int): String return _input.substring(from, to);

	public function matchAt(re: EReg, pos: Int): Bool {
		if (pos == _at && !entered) {
			entered = true;
			_during();
		}
		return _input.matchAt(re, pos);
	}

	public function bytes(from: Int, to: Int): Bytes return _input.bytes(from, to);

}
