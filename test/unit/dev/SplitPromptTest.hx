package unit.dev;

import dev.SplitApply;
import sys.FileSystem;
import sys.io.File;

/**
 * The splitter's prompt names the refusal file `dev split-apply` writes: the pipeline's `split_apply` state saves the list as
 * `<logs>/<name>.json` and the tool writes `<name>.refusal.txt` beside it, and the prompt must name that file.
 */
@:nullSafety(Strict) final class SplitPromptTest extends Test {

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final LIST_FILE: EReg = ~/f="\$WT-logs\/([^"]+)"/;
	private static final QUOTES: String = '«cut it»';

	@:pin('guard')
	public function testThePromptCarriesTheStdoutOnceAndNamesTheRefusalFile(): Void {
		final text: String = File.getContent(PIPELINE);
		final from: Int = text.indexOf('prompt: &split_prompt');
		final to: Int = text.indexOf('transitions:', from);
		Assert.isTrue(from >= 0 && to > from, 'the split_prompt anchor is in the pipeline');
		final prompt: String = text.substring(from, to);
		Assert.equals(1, prompt.split('{{stdout}}').length - 1);
		Assert.stringContains('{{context.wt}}-logs/${refusalName()}', prompt);
	}

	@:pin('control')
	@:killer('M-SPLIT-REFUSAL-NAME')
	public function testTheToolWritesTheFileThePromptNames(): Void {
		TempDir.with(dir -> {
			FileSystem.createDirectory(dir.file('src'));
			File.saveContent(dir.file('src/B.hx'), '');
			final list: String = dir.file(listName());
			File.saveContent(list, '[{"id": "NEW-1", "difficulty": 4, "touches": ["src/B.hx"], "text": "$QUOTES"}]');
			File.saveContent(dir.file('queue.yaml'), queue());
			final code: Int = SplitApply.main([
				'PAR-1',
				'--lines',
				list,
				'--repo',
				dir.path,
				'--queue',
				dir.file('queue.yaml'),
				'--queue-cli',
				'unused'
			]);
			Assert.equals(SplitApply.EXIT_REFUSED, code);
			Assert.isTrue(FileSystem.exists(dir.file(refusalName())));
		});
	}

	/** The name of the list file `split_apply` saves under the logs directory. */
	private static function listName(): String {
		final text: String = File.getContent(PIPELINE);
		Assert.isTrue(LIST_FILE.matchSub(text, text.indexOf('\n  split_apply:')), 'split_apply saves the list in the logs directory');
		return LIST_FILE.matched(1);
	}

	/** The refusal file beside that list: its name without the extension, then `.refusal.txt`. */
	private static function refusalName(): String {
		final name: String = listName();
		return '${name.substring(0, name.lastIndexOf('.'))}.refusal.txt';
	}

	private static function queue(): String {
		return [
			'tasks:',
			'  - id: PAR-1',
			'    status: running',
			'    difficulty: 9',
			'    touches: [ src/A.hx ]',
			'    text: |-',
			'      User: $QUOTES',
			'  - id: OPEN-1',
			'    status: pending',
			'    difficulty: 3',
			'    touches: [ src/B.hx ]',
			'    text: |-',
			'      open line',
			''
		].join('\n');
	}

}
