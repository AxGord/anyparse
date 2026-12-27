package dev;

import dev.ReleaseWorld.HttpAnswer;
import devkit.Command;
import devkit.TempDir;
import haxe.Exception;
import sys.io.File;

/** The one answer to "what does the network say to `dev release`": `gh` and `curl` as they are on this machine. */
@:nullSafety(Strict) final class ReleaseNetwork {

	/** The limit of one `gh` or `curl` call. */
	private static inline final CALL_LIMIT_MS: Int = 60000;

	/** The world as it is, seen from the checkout `repo`. */
	public static function of(repo: String): ReleaseWorld {
		return {
			repo: repo,
			gh: words -> Command.of(['gh'].concat(words)).timeout(CALL_LIMIT_MS).text(),
			get: get,
			env: Sys.getEnv,
			pause: anyparse.proc.Sleep.pause.bind(),
			today: DateTools.format(Date.now(), '%Y-%m-%d')
		};
	}

	private static function get(url: String): HttpAnswer {
		return TempDir.with(dir -> {
			final body: String = dir.file('body');
			final words: Array<String> = [
				'curl',
				'--silent',
				'--show-error',
				'--output',
				body,
				'--write-out',
				'%{http_code}',
				url
			];
			final status: Int = Std.parseInt(Command.of(words).timeout(CALL_LIMIT_MS).text())
				?? throw new Exception('curl named no status for $url');
			return ({ status: status, body: File.getContent(body) }: HttpAnswer);
		});
	}

}
