package dev;

import devkit.Args;

/**
 * The one answer to "what do the options of `dev battery` ask of its gate record and its jvm probe": whether the run is quick,
 * the record it is offered, how much of the probe it runs and where a red probe is filed.
 */
@:nullSafety(Strict) final class BatteryAsk {

	public final quick: Bool;

	/** The gate record offered (`--reuse`), or null. */
	public final reuse: Null<String>;

	/**
	 * The file listing the classes the offered record's impact suite may stand for (`--reuse-impact`, given beside `--only` by a
	 * land of a commit gated on another machine), or null: the run then measures its own.
	 */
	public final reuseImpact: Null<String>;

	/** Whether the whole jvm probe runs, not its compile alone: in a full battery, or in a quick one asked with `--jvm`. */
	public final jvmFull: Bool;

	/** Whether the jvm probe is off (`--no-jvm`). */
	public final jvmOff: Bool;

	/** The queue document a red whole probe is filed in (`--queue`, a land's), or null. */
	public final queue: Null<String>;

	public function new(args: Args) {
		final jvm: Bool = args.flag('--jvm');
		quick = args.flag('--quick');
		reuse = args.option('--reuse');
		reuseImpact = args.option('--reuse-impact');
		jvmFull = jvm || !quick;
		jvmOff = args.flag('--no-jvm');
		queue = args.option('--queue');
		if (jvm && jvmOff) throw new UsageError('pass --jvm or --no-jvm, not both');
	}

}
