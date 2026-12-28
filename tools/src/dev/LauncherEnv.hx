package dev;

import haxe.io.Path;

/**
 * The one answer to "how does a tool run a Haxe query through the launcher of a checkout": always its `bin/apq`. A checkout from
 * before the rename to `APQ_` is not supported: the bases the tools check out are commits of the main branch a live slice starts from.
 */
@:nullSafety(Strict) final class LauncherEnv {

	/**
	 * The launcher a tree runs its engine through, relative to the tree.
	 */
	public static final LAUNCHER: String = 'bin/apq';

	/** What a Haxe call names right after its command: the grammar of an argument whose extension names none (a directory). */
	public static final HAXE_DEFAULT: Array<String> = ['--lang-default', 'haxe'];

	/** The argv running the query `args` (its command first) through the launcher of `tree`, Haxe by default. */
	public static function haxeCall(tree: String, args: Array<String>): Array<String> {
		final launcher: Array<String> = ['sh', Path.join([tree, LAUNCHER])];
		return args.length == 0 ? launcher : launcher.concat([args[0]]).concat(HAXE_DEFAULT).concat(args.slice(1));
	}

}
