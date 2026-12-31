package devkit;

import anyparse.proc.ProcessRun;

using StringTools;
using Lambda;

/**
 * What one `Command` run produced: its exit `status` (null when it gave none), both streams, and `failure` — non-empty
 * only when no status could be had at all (not launched, killed by its timeout, out-wrote the stream cap).
 */
@:nullSafety(Strict) final class Result {

	/** The signal the kernel ends a process with when memory runs out. */
	public static final KILL: String = 'SIGKILL';

	/** What a shell adds to the number of the signal that ended a command to make its exit status. */
	private static inline final SIGNALLED: Int = 128;

	/** The signals an exit status is read back to, by number: those every system numbers alike. */
	private static final SIGNALS: Map<Int, String> = [
		1 => 'SIGHUP',
		2 => 'SIGINT',
		4 => 'SIGILL',
		5 => 'SIGTRAP',
		6 => 'SIGABRT',
		8 => 'SIGFPE',
		9 => KILL,
		11 => 'SIGSEGV',
		15 => 'SIGTERM'
	];

	/** The signals that end a run from outside: hang-up, interrupt, kill, terminate. A program that crashes raises another one. */
	private static final OUTSIDE_SIGNALS: Array<String> = ['SIGHUP', 'SIGINT', KILL, 'SIGTERM'];

	/** Whether the command ran and exited 0. */
	public var ok(get, never): Bool;

	/**
	 * Whether a signal this run did not send ended the command, the kernel's kill and a crash alike: it gave no status and the
	 * run knows no failure of its own, or a shell passed on the status of a signalled child. `cut` tells the two apart.
	 */
	public var killed(get, never): Bool;

	/**
	 * Whether the command did not end by itself: one of `OUTSIDE_SIGNALS` ended it or the child whose status a shell passed on,
	 * or it gave no status and no signal is known (our own time limit). A crash is the program's own end.
	 */
	public var cut(get, never): Bool;

	/** The command as `Command.toString` shows it, for messages. */
	public final command: String;

	public final status: Null<Int>;
	public final out: String;
	public final err: String;
	public final failure: String;

	/** The signal that ended the command or, by the status a shell passed on, its child; null when none did or the run cannot say which. */
	public final signal: Null<String>;

	public function new(command: String, run: ProcessRun) {
		this.command = command;
		status = run.status;
		out = run.out;
		err = run.err;
		failure = run.failure;
		final ended: Null<Int> = run.status;
		signal = run.signal ?? (ended == null ? null : SIGNALS[ended - SIGNALLED]);
	}

	private inline function get_ok(): Bool {
		return status == 0;
	}

	private function get_cut(): Bool {
		final by: Null<String> = signal;
		return by == null ? status == null : OUTSIDE_SIGNALS.contains(by);
	}

	private inline function get_killed(): Bool {
		return failure == '' && (status == null || signal != null);
	}

	/** The lines of `out` without their `\n`; a final line break ends the last line rather than starting an empty one. */
	public function lines(): Array<String> {
		if (out == '') return [];
		final all: Array<String> = out.split('\n');
		if (all[all.length - 1] == '') all.pop();
		return all;
	}

	/** This result when `ok`; otherwise throws `CommandFailed`, which names the command and why. */
	public function check(): Result {
		if (!ok) throw new CommandFailed(this);
		return this;
	}

	/** The first line of either stream (or of `failure`) that reads like an error, else the first line; for one-line reports. */
	public function firstError(): String {
		final lines: Array<String> = '$err\n$out\n$failure'.split('\n').map(l -> l.trim()).filter(l -> l != '');
		final error: Null<String> = lines.find(l ->
			~/error|Error|ERROR|FAIL|fail|not found|refused|CONFLICT/.match(l) && l.indexOf('Warning') < 0
		);
		return error ?? lines[0] ?? 'exited $status';
	}

	/** This result with its standard output dropped: a compile run with `-v` chatters there, its errors are on the other stream. */
	public function errorsOnly(): Result {
		return new Result(command, {
			status: status,
			out: '',
			err: err,
			failure: failure,
			overflowed: false,
			signal: signal
		});
	}

}
