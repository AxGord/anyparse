package dev;

import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;

/** The target a probe run is built for, the command that builds it, and the command that runs it. */
typedef ProbeCommands = { target: String, build: Command, run: Command };

/**
 * `dev jvm-portability [--no-build | --compile-only] [<path>...]` — the static-target probe (`JvmPortability`) built for `--jvm`
 * from `tools/jvm-portability.hxml` and run under `java`, its report passed through. The probe stays a JVM build of its own:
 * that compile IS the check, so it never joins `bin/dev.js`. Exits 0 only when the core compiled and the probe's gate
 * line holds (`wrote == files`, `threw == 0`) — docs/testing.md § "The core stays target-independent"; with `--compile-only`,
 * when the core compiled. `--cpp` builds and runs the same probe for hxcpp from `tools/hxcpp-portability.hxml`, the one
 * target whose C++ compiler reads the generated literals a second time.
 */
@:nullSafety(Strict) final class JvmProbe {

	public static inline final USAGE: String =
		'usage: dev jvm-portability [--cpp] [--no-build | --compile-only] [--repo <tree>] [<path>...]';

	/** The group of the gate line's `threw=` count. */
	private static inline final THREW_GROUP: Int = 3;

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		final repo: String = Repo.resolve(args.option('--repo'));
		final noBuild: Bool = args.flag('--no-build');
		final compileOnly: Bool = args.flag('--compile-only');
		if (noBuild && compileOnly) throw new UsageError('--no-build and --compile-only leave nothing to do');
		final probe: ProbeCommands = commands(args);
		if (!noBuild) {
			final build: Result = probe.build.at(repo).run();
			if (!build.ok) {
				Sys.stderr().writeString('${build.out}${build.err}dev jvm-portability: the core no longer compiles for ${probe.target}\n');
				return 1;
			}
		}
		if (compileOnly) return 0;
		final run: Result = probe.run.at(repo).run();
		Sys.print(run.out);
		Sys.stderr().writeString(run.err);
		final why: Null<String> = refusal(run);
		if (why == null) return 0;
		Sys.stderr().writeString('dev jvm-portability: $why\n');
		return 1;
	}

	/**
	 * The build and the run `args` asks for: the `--jvm` pair, or with `--cpp` the hxcpp one; every remaining
	 * argument is a path handed to the run.
	 */
	public static function commands(args: Args): ProbeCommands {
		final cpp: Bool = args.flag('--cpp');
		final paths: Array<String> = args.rest([]);
		return cpp
			? { target: 'hxcpp', build: cmd('haxe tools/hxcpp-portability.hxml'), run: cmd('bin/hxcpp-portability/JvmPortability $paths') }
			: { target: '--jvm', build: cmd('haxe tools/jvm-portability.hxml'), run: cmd('java -jar bin/jvm-portability.jar $paths') };
	}

	/** Why the probe run `run` fails its gate, or null when it holds. */
	public static function refusal(run: Result): Null<String> {
		if (!run.ok) return run.failure != '' ? run.failure : 'the probe exited ${run.status}';
		final gate: EReg = ~/^gate: files=(\d+) wrote=(\d+) threw=(\d+)/m;
		return if (!gate.match(run.out))
			'the probe printed no gate line'
		else if (gate.matched(THREW_GROUP) != '0')
			'the portability probe threw (a parse failure or a comment loss, never a formatting difference)'
		else if (gate.matched(1) != gate.matched(2))
			'the probe wrote ${gate.matched(2)} of ${gate.matched(1)} file(s)'
		else
			null;
	}

}
