package devkit;

import haxe.Exception;

using StringTools;

/** A command line a subcommand cannot read: the CLI prints the message with the usage and exits 2. */
class UsageError extends Exception {}

/**
 * The command line of one subcommand, taken apart in the order a tool asks for it: flags and options first (each in
 * either `--name value` or `--name=value` form, anywhere on the line), the positionals last — which is also where an
 * option nobody asked for is refused. Everything after a bare `--` is positional.
 */
@:nullSafety(Strict) final class Args {

	private final _rest: Array<String>;
	private final _tail: Array<String>;

	public function new(argv: Array<String>) {
		final cut: Int = argv.indexOf('--');
		_rest = cut < 0 ? argv.copy() : argv.slice(0, cut);
		_tail = cut < 0 ? [] : argv.slice(cut + 1);
	}

	/** Whether the flag `name` is given; takes every occurrence. */
	public function flag(name: String): Bool {
		final given: Bool = _rest.contains(name);
		while (_rest.remove(name)) {}
		return given;
	}

	/** The value of the option `name` (its last occurrence), or null when it is not given. */
	public function option(name: String): Null<String> {
		final values: Null<Array<String>> = take(name, 1);
		return values == null ? null : values[0];
	}

	/** The `count` values of the option `name` (its last occurrence), or null when it is not given. */
	public function values(name: String, count: Int): Null<Array<String>> {
		return take(name, count);
	}

	/** The value of every occurrence of the repeatable option `name`, in command-line order; empty when it is not given. */
	public function options(name: String): Array<String> {
		return every(name, 1).map(values -> values[0]);
	}

	/**
	 * The positionals, once every flag and option is taken: the `names.length` required ones, named by `names` in a
	 * refusal, then at most `optional.length` more. An unknown option or a missing or extra positional throws `UsageError`.
	 */
	public function positionals(names: Array<String>, ?optional: Array<String>): Array<String> {
		final all: Array<String> = rest(names);
		final most: Int = names.length + (optional?.length ?? 0);
		if (all.length > most) throw new UsageError('unexpected ${all.slice(most).join(' ')}');
		return all;
	}

	/**
	 * Every positional, once every flag and option is taken: the `names.length` required ones first, named by `names` in
	 * a refusal, then any number more. An unknown option or a missing positional throws `UsageError`.
	 */
	public function rest(names: Array<String>): Array<String> {
		final all: Array<String> = left();
		if (all.length < names.length) throw new UsageError('missing ${names.slice(all.length).join(' ')}');
		return all;
	}

	/** Refuse anything left once every flag and option is taken: the end of a command line that takes no positionals. */
	public function done(): Void {
		final all: Array<String> = left();
		if (all.length > 0) throw new UsageError('unexpected ${all.join(' ')}');
	}

	/**
	 * The option `name` (its last occurrence) as a whole number from 0 up, or null when it is not given. Any other value, a
	 * number with a tail too, throws `UsageError`.
	 */
	public function count(name: String): Null<Int> {
		final value: Null<String> = option(name);
		if (value == null) return null;
		final parsed: Null<Int> = Std.parseInt(value);
		if (parsed == null || parsed < 0 || '$parsed' != value) throw new UsageError('$name takes a whole number, not $value');
		return parsed;
	}

	/** What is left of the command line, refusing an option nobody took. */
	private function left(): Array<String> {
		for (arg in _rest) if (arg.startsWith('-') && arg != '-') throw new UsageError('unknown option $arg');
		return _rest.concat(_tail);
	}

	/** Take every occurrence of the option `name` with its `count` values; answers the last one's. */
	private function take(name: String, count: Int): Null<Array<String>> {
		final all: Array<Array<String>> = every(name, count);
		return all.length == 0 ? null : all[all.length - 1];
	}

	/** Take every occurrence of the option `name` with its `count` values; answers each one's, in command-line order. */
	private function every(name: String, count: Int): Array<Array<String>> {
		final found: Array<Array<String>> = [];
		var i: Int = 0;
		while (i < _rest.length) {
			final arg: String = _rest[i];
			if (arg.startsWith('$name=') && count == 1) {
				found.push([arg.substr(name.length + 1)]);
				_rest.splice(i, 1);
			} else if (arg == name) {
				if (_rest.length - i - 1 < count) throw new UsageError('$name needs $count value(s)');
				found.push(_rest.slice(i + 1, i + 1 + count));
				_rest.splice(i, count + 1);
			} else {
				i++;
			}
		}
		return found;
	}

}
