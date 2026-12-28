package unit.grammar.markdown;

import dev.TolerantPaths;
import devkit.Cmd.cmd;
import sys.io.File;
import unit.grammar.markdown.MarkdownAssertions.roundTrip;

/**
 * This repository's own documents, which the Markdown grammar reads whole and writes back byte for byte. The paths of
 * `TolerantPaths` stay out: a commit that touches only them lands with no suite, on the ground that no test reads them.
 */
@:nullSafety(Strict) final class MarkdownCorpusTest extends Test {

	@:pin('control')
	@:killer('M-MARKDOWN-SKIPS-BLANKS')
	public function testEveryTrackedDocumentRoundTrips(): Void {
		final paths: Array<String> = cmd('git ls-files docs/*.md README.md').run().lines().filter(path -> !TolerantPaths.covers(path));
		Assert.isTrue(
			paths.contains('README.md') && paths.contains('docs/guide/grammar.md') && paths.contains('docs/cli-query-tool.md'),
			'the list holds the tracked documents'
		);
		for (path in paths) {
			final source: String = File.getContent(path);
			final blocks: Int = roundTrip(source, path).length;
			Assert.equals(blocks, MarkdownSpanParser.parse(source).blocks.length, '$path: both readers find the same blocks');
		}
	}

}
