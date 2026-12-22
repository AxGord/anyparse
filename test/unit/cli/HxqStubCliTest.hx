package unit.cli;

import anyparse.query.Cli;
import anyparse.query.cli.CliRegistry;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;
import haxe.io.Path;
import sys.io.File;

using StringTools;

/**
 * The retired `bin/hxq`, run as the executable a shell finds: whatever it is asked, it names `apq` on stderr, prints nothing on
 * stdout and fails, so a caller never takes its silence for an empty answer. Nothing tracked sends a session to it, and a bare
 * `apq` does not inherit the preset's Haxe: only a call that asks for it is one Haxe run.
 */
@:nullSafety(Strict) final class HxqStubCliTest extends Test {

	/** The directory of the workflow prompts, whose text a session follows as commands. */
	private static final WORKFLOWS: String = '.claude/workflows';

	/** The query reference the CLI contract sends a reader to: every command in it is meant to be typed. */
	private static final QUERY_REFERENCE: String = 'docs/cli-query-phase0-queries.md';

	@:pin('guard')
	public function testEveryCallNamesTheNewCommandAndFails(): Void {
		final stub: String = Path.join([CliFixture.repoRoot(), 'bin/hxq']);
		for (args in [[], ['--help'], ['refs', 'Bits', 'src', '--decls']]) {
			final run: Result = Command.of([stub].concat(args)).at(CliFixture.repoRoot()).run();
			final call: String = 'hxq ${args.join(' ')}';
			Assert.equals(1, run.status, call);
			Assert.equals('', run.out, call);
			Assert.equals('hxq was renamed to apq\n', run.err, call);
		}
	}

	/** `hxq-bugs.md` is a file, not a call, and `hxqb-` opens a branch name. */
	@:pin('guard')
	public function testNoLiveInstructionNamesTheRetiredCommand(): Void {
		final root: String = CliFixture.repoRoot();
		final files: Array<String> = cmd('git ls-files -- $WORKFLOWS').at(root).lines();
		Assert.isTrue(files.contains('$WORKFLOWS/slice-worker.yaml'), 'the prompts are read');
		files.push(QUERY_REFERENCE);
		final retired: EReg = ~/(^|[^\w-])hxq(-write)?($|[^\w-])/;
		for (file in files) for (index => line in File.getContent(Path.join([root, file])).split('\n'))
			Assert.isFalse(retired.match(line), '$file:${index + 1} names the retired command');
	}

	/** The project config hides no grammar from a bare call: a directory of Mermaid files is checked with no `--lang`. */
	@:pin('guard')
	public function testABareCallFindsTheGrammarOfADirectoryWithNoHaxeFile(): Void {
		Assert.stringContains(' of 3 file(s) would be rewritten', formatCheck(['test/corpus/mermaid/demo']));
	}

	/** A directory of this project holding Haxe and JSON files runs once per grammar, and as Haxe alone when the call says so. */
	@:pin('guard')
	public function testAMixedDirectoryIsHaxeAloneOnlyWhenAsked(): Void {
		final bare: String = formatCheck(['tools/typer-facts/guards']);
		Assert.stringContains('--lang haxe (run 1 of 2)', bare);
		Assert.stringContains('--lang json (run 2 of 2)', bare);
		final asked: String = formatCheck(['--lang', 'haxe', 'tools/typer-facts/guards']);
		Assert.isFalse(asked.contains('--lang'), asked);
		Assert.stringContains(' of 1 file(s) would be rewritten', asked);
	}

	/** The help of every command names `apq` alone, the examples included. */
	@:pin('guard')
	public function testNoHelpTextNamesTheRetiredCommand(): Void {
		final help: Map<String, String> = [
			for (command in CliRegistry.commands()) command.name() => CliFixture.captureStdout(command.usage)
		];
		for (name => text in help) Assert.isFalse(~/\bhxq\b/.match(text), name);
		Assert.stringContains('`apq lit trailOptShapeGate src/` finds both literals and identifier\n', help['lit'] ?? '');
		Assert.stringContains('Closes the dogfood gap: apq walkers silently skip unparseable files;\n', help['self-status'] ?? '');
	}

	/** What `apq fmt --list <args>` says on stderr through the process entry, the last argument a path of this repository. */
	private static function formatCheck(args: Array<String>): String {
		final target: String = Path.join([CliFixture.repoRoot(), args[args.length - 1]]);
		final argv: Array<String> = ['fmt', '--list'].concat(args.slice(0, args.length - 1)).concat([target]);
		return CliFixture.captureStderr(() -> CliFixture.captureStdout(() -> Assert.equals(0, Cli.run(argv, true), argv.join(' '))));
	}

}
