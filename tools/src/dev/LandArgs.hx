package dev;

import dev.BaselineWarm.WarmRecipe;
import dev.LandCloud.CloudAsk;
import devkit.Args;

/**
 * The one answer to "what does the command line of `dev land` say": every option of it, read BEFORE the positionals —
 * `Args.positionals` refuses an option not yet taken, so a read placed after it makes that option unknown. The options
 * a command line leaves out are null or empty.
 */
@:nullSafety(Strict) final class LandArgs {

	public final branch: String;
	public final message: Null<String>;
	public final trailers: Array<String>;
	public final noBattery: Bool;
	public final allowBlast: Bool;
	public final snapshot: Bool;
	public final allow: Array<String>;
	public final full: Bool;
	public final repo: Null<String>;
	public final logs: Null<String>;
	public final resolve: Array<String>;
	public final queue: Null<String>;
	public final probeAdditions: Null<String>;
	public final recipe: WarmRecipe;

	/** The seconds to wait for the land lock this process takes itself (`--lock-wait`), or null when it takes none. */
	public final lockWait: Null<Int>;

	/** What a cloud session returned and the rows this machine runs need (`--cloud`), or null for a slice gated here. */
	public final cloud: Null<CloudAsk>;

	public function new(argv: Array<String>) {
		final args: Args = new Args(argv);
		message = args.option('-m');
		trailers = Land.metricTrailers(args.option('--rounds'), args.option('--tokens'));
		noBattery = args.flag(Land.NO_BATTERY);
		allowBlast = args.flag('--allow-blast');
		snapshot = args.flag('--snapshot');
		allow = args.options('--allow');
		full = args.flag('--full');
		repo = args.option('--repo');
		logs = args.option('--logs');
		resolve = args.options('--resolve');
		queue = args.option('--queue');
		probeAdditions = args.option('--probe-additions');
		recipe = { frozen: args.options('--warm-frozen'), infra: args.options('--warm-infra') };
		lockWait = args.count(LandHold.OPTION);
		final returned: Null<String> = args.option('--cloud');
		cloud = returned == null ? null : { dir: returned, infra: recipe.infra, allow: allow };
		branch = args.positionals(['<branch>'])[0];
	}

}
