package unit.dev;

import sys.io.File;
import unit.cli.CliFixture;

/** A clock on which a timer of hours ends within moments, so a test meets a limit of hours without the wait. */
@:nullSafety(Strict) final class FastHours {

	/** Run `body`; in every node process it starts, a timer of an hour or more takes `hourMs` milliseconds an hour. */
	public static function with(hourMs: Int, body: () -> Void): Void {
		TempDir.with(dir -> {
			final preload: String = dir.file('fast-hours.js');
			File.saveContent(
				preload,
				'const real=setTimeout,hour=3600000;'
				+ 'globalThis.setTimeout=(run,ms,...rest)=>real(run,ms>=hour?ms/hour*$hourMs:ms,...rest);'
			);
			CliFixture.withEnvironment(['NODE_OPTIONS' => '--require $preload'], body);
		});
	}

}
