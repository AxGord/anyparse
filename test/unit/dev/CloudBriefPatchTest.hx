package unit.dev;

import dev.CloudBrief;
import dev.LandCloud;
import dev.QueueFile;
import dev.Repo;
import devkit.Command;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** The commands by which the brief of a cloud session collects its result, run on a scratch worktree. */
@:nullSafety(Strict) final class CloudBriefPatchTest extends Test {

	private static final LINE: String = 'tasks:\n  - id: C-1\n    status: running\n    difficulty: 2\n    text: |-\n      Do it.\n';
	private static final PLAIN: String = 'Co-Authored-By: Claude <noreply@anthropic.com>';

	/** The session may push no model's name, and a patch it leaves out is lost with its machine. */
	@:pin('guard')
	public function testTheReturnedPatchNamesNoModel(): Void {
		withTree((tree, collect) -> {
			slice(tree, 'Co-Authored-By: Claude Model 9.9 <noreply@anthropic.com>');
			// a stopped run can leave staged work, which the amend must not take in
			File.saveContent('$tree/left.txt', 'staged');
			Command.of(['git', 'add', 'left.txt']).at(tree).check();
			final gated: String = asked(tree, 'HEAD^{tree}');
			final base: String = asked(tree, 'HEAD^');
			final patch: String = collect() ?? '';
			Assert.stringContains(PLAIN, patch);
			Assert.isFalse(patch.contains('Model 9.9'), patch);
			Assert.stringContains('var gated', patch);
			Assert.equals(gated, asked(tree, 'HEAD^{tree}'));
			Assert.equals(base, asked(tree, 'HEAD^'));
		});
	}

	@:pin('guard')
	public function testACommitThatNamesNoModelStaysAsItIs(): Void {
		withTree((tree, collect) -> {
			slice(tree, PLAIN);
			final tip: String = asked(tree, 'HEAD');
			Assert.stringContains('From $tip ', collect() ?? '');
			Assert.equals(tip, asked(tree, 'HEAD'));
		});
	}

	/** The last commit of such a worktree is main's own. */
	@:pin('guard')
	public function testAWorktreeWithoutACommitOfTheSliceSendsNoPatch(): Void {
		withTree((tree, collect) -> {
			final tip: String = asked(tree, 'HEAD');
			Assert.isNull(collect());
			Assert.equals(tip, asked(tree, 'HEAD'));
		});
	}

	/** Gives `body` a worktree on a branch of its own, and what runs the brief's commands over it and answers the patch they leave. */
	private static function withTree(body: (tree: String, collect: () -> Null<String>) -> Void): Void {
		TempDir.with(dir -> {
			final tree: String = LiveGitTree.make(dir);
			for (words in [
				['config', 'user.name', 't'],
				['config', 'user.email', 't@t'],
				['checkout', '-q', '-b', 'slice']
			]) Command.of(['git'].concat(words)).at(tree).check();
			body(tree, () -> {
				final commands: String = collecting().replace('<wt>', tree);
				final printed: Array<String> = Command.of(['sh', '-c', commands]).at(tree).env('TMPDIR', dir.path).lines();
				final patch: String = Path.join([printed[0] ?? '', LandCloud.PATCH]);
				return FileSystem.exists(patch) ? File.getContent(patch) : null;
			});
		});
	}

	private static function slice(tree: String, trailer: String): Void {
		File.saveContent('$tree/a.hx', 'class A { var gated: Int; }\n');
		LiveGitTree.commit(tree, 'slice\n\nwhy\n\n$trailer');
	}

	private static function asked(tree: String, rev: String): String {
		return Command.of(['git', 'rev-parse', rev]).at(tree).lines().join('');
	}

	/** The one shell block of the filled brief that writes the patch. */
	private static function collecting(): String {
		final line: QueueLine = QueueFile.find(LINE, 'C-1') ?? throw new Exception('no line C-1');
		final brief: String = CloudBrief.compose(File.getContent('${Repo.ofScript() ?? '.'}/${CloudBrief.TEMPLATE}'), line);
		final writing: Array<String> = MarkdownFences.of(brief, 'sh').filter(text -> text.contains(LandCloud.PATCH));
		Assert.equals(1, writing.length);
		return writing[0] ?? '';
	}

}
