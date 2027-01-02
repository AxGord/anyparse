package unit.dev;

import dev.MergeBrief;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/** The two briefs of a conflict, whole: what the reader of either learns of the places the merge driver left. */
@:nullSafety(Strict) final class MergeBriefTest extends Test {

	private static final BRANCH: String = 'batch/hxqb-S2';

	/**
	 * The brief of a round leaves out what only this machine can use: the choices and the queue. What main took after the commit
	 * the landing stands on is in neither.
	 */
	@:pin('control')
	@:killer('M-MERGE-BRIEF-SLICES-UNNAMED', 'M-MERGE-BRIEF-ASKS-MAIN')
	public function testEachPlaceStandsUnderWhatBothSidesDidToItsFile(): Void {
		TempDir.with(scratch -> {
			final repo: String = LiveGitTree.make(scratch);
			final logs: String = scratch.file('logs');
			final queue: String = scratch.file('queue.md');

			for (words in [
				['config', 'user.name', 't'],
				['config', 'user.email', 't@t'],
				['checkout', '-q', '-b', BRANCH]
			]) CloudResultFixture.tell(repo, words);
			changes(repo, 'one.txt', 'theirs', 'slice');
			CloudResultFixture.tell(repo, ['checkout', '-q', 'main']);
			changes(repo, 'one.txt', 'ours', 'landed\n\nSlice: S1');
			changes(repo, 'two.txt', 'ours', 'by hand');
			for (dir in ['$repo/bin', logs]) FileSystem.createDirectory(dir);
			File.saveContent('$repo/bin/apq.js', 'console.log(process.argv.slice(2).join(" "));\n');
			File.saveContent(queue, '- [x] S1 the first\n- [>] S2 the second\n');
			final head: String = CloudResultFixture.git(repo, ['rev-parse', '--short', 'HEAD']);
			changes(repo, 'one.txt', 'later', 'landed after\n\nSlice: S9');
			final base: String = CloudResultFixture.git(repo, ['rev-parse', '--short', '$BRANCH^']);
			final again: String = 'node bin/dev.js land $BRANCH --cloud \'/c\' --resolve';
			function whole(first: String, second: String, below: (place: String) -> String): String {
				return '# Merge brief: `$BRANCH` onto `$head` (base `$base`)\n\n'
					+ 'Each place below was changed by both sides differently; `apq merge-file` merged everything else.\n\n## `one.txt`\n\n'
					+ 'Ours (`$head`) since the base — slices S1:\n\n```\nchanged $base..$head one.txt\n```\n$first\nTheirs (`$BRANCH'
					+ '`, slice S2):\n\n```\nchanged $base..$BRANCH one.txt\n```\n$second\n### `A.f` — both edited\n\n'
					+ below('one.txt#A.f')
					+ '\n### `A.g` — added twice\n\n'
					+ below('one.txt#A.g')
					+ '\n## `two.txt`\n\nOurs (`$head`) since the base — slices none named:\n\n```\nchanged $base..$head two.txt\n```\n\n'
					+ 'Theirs (`$BRANCH`, slice S2):\n\n```\nchanged $base..$BRANCH two.txt\n```\n$second\n### `B` — both edited\n\n'
					+ below('two.txt#B');
			}
			final file: String = MergeBrief.write(repo, head, BRANCH, logs, [
				{ path: 'one.txt', key: 'A.f', sides: 'both edited' },
				{ path: 'one.txt', key: 'A.g', sides: 'added twice' },
				{ path: 'two.txt', key: 'B', sides: 'both edited' }
			], queue, { dir: '/c', infra: [], allow: [] });
			final unfit: String = '- none fits: a fix round of S2 — rebase `$BRANCH` onto HEAD with this brief and gate it again\n';
			Assert.equals(
				whole(
					'\n> - [x] S1 the first\n', '\n> - [>] S2 the second\n',
					place -> MergeBrief.CHOICES.map(choice -> '- $choice: `$again \'$place=$choice\'`\n').join('') + unfit
				),
				File.getContent(file)
			);
			Assert.equals(whole('', '', _ -> ''), File.getContent(Path.join([logs, MergeBrief.ROUND])));
		});
	}

	private static function changes(repo: String, file: String, text: String, message: String): Void {
		File.saveContent('$repo/$file', '$text\n');
		CloudResultFixture.tell(repo, ['add', file]);
		LiveGitTree.commit(repo, message);
	}

}
