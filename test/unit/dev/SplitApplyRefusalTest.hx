package unit.dev;

import dev.SplitApply;
import sys.FileSystem;
import sys.io.File;

/**
 * `dev split-apply`: a refusal naming many open lines stays short enough
 * for a prompt the driver copies verbatim, the full text in a file.
 */
@:nullSafety(Strict) final class SplitApplyRefusalTest extends Test {

	private static final QUOTES: String = '«cut it»';
	private static final OPEN_LINES: Int = 80;
	private static final PROMPT_LIMIT: Int = 1500;

	@:pin('control')
	@:killer('M-SPLIT-REFUSAL-CAP')
	public function testEightyOverlapsGiveOneRefusalLinePerNewLine(): Void {
		TempDir.with(dir -> {
			final verdict: SplitVerdict = SplitApply.check('PAR-1', '[${line('NEW-1')}, ${line('NEW-2')}]', queue(distinct()), tree(dir));
			Assert.equals(2, verdict.problems.length);
			Assert.isTrue(verdict.problems.join('\n').length < PROMPT_LIMIT, 'the refusal fits a verbatim prompt');
			Assert.equals(2 * OPEN_LINES, verdict.detail.length);
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-BACKLOG-WARNS')
	public function testABacklogOverlapOnlyWarns(): Void {
		TempDir.with(dir -> {
			final verdict: SplitVerdict = SplitApply.check(
				'PAR-1', '[${line('NEW-1')}]', queue([open('BACK-1', 'backlog', 'src/A.hx')]), tree(dir)
			);
			Assert.same([], verdict.problems);
			Assert.equals(1, verdict.warnings.length);
			Assert.same(['NEW-1: BACK-1 (backlog) is open on the touched path src (warning only)'], verdict.detail);
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-HOT-WARNS')
	public function testAWidelyTouchedFileOnlyWarns(): Void {
		TempDir.with(dir -> {
			final verdict: SplitVerdict = SplitApply.check(
				'PAR-1', '[${line('NEW-1', 'src/A.hx')}]', queue([ for (index in 0...9) open('HOT-$index', 'pending', 'src/A.hx') ]),
				tree(dir)
			);
			Assert.same([], verdict.problems);
			Assert.equals(1, verdict.warnings.length);
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-REFUSAL-FILE')
	public function testTheFullRefusalGoesToAFileNextToTheList(): Void {
		TempDir.with(dir -> {
			File.saveContent(dir.file('lines.json'), '[${line('NEW-1')}, ${line('NEW-2')}]');
			File.saveContent(dir.file('queue.yaml'), queue(distinct()));
			final code: Int = SplitApply.main([
				'PAR-1',
				'--lines',
				dir.file('lines.json'),
				'--repo',
				tree(dir),
				'--queue',
				dir.file('queue.yaml'),
				'--queue-cli',
				'unused'
			]);
			Assert.equals(SplitApply.EXIT_REFUSED, code);
			final full: Array<String> = File.getContent(dir.file('lines.refusal.txt')).split('is open on');
			Assert.equals(2 * OPEN_LINES + 1, full.length);
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-OWNER-BEFORE-STATUS')
	public function testASameOwnerBacklogLineStillRefuses(): Void {
		TempDir.with(dir -> {
			final list: String = '[{"id": "NEW-1", "difficulty": 4, "owner": "Own", "touches": ["src/A.hx"], "text": "$QUOTES"}]';
			final verdict: SplitVerdict = SplitApply.check('PAR-1', list, queue([open('BACK-1', 'backlog', 'src/Z.hx', 'Own')]), tree(dir));
			Assert.equals(1, verdict.problems.length);
			Assert.same(['NEW-1: BACK-1 (backlog) is open on the same owner Own'], verdict.detail);
			Assert.same([], verdict.warnings);
		});
	}

	public function testAnEndedLineAndALineOfThePartsOwnIdAreNoOverlap(): Void {
		TempDir.with(dir -> {
			final lines: Array<String> = [open('ENDED-1', 'done', 'src/A.hx'), open('NEW-1', 'pending', 'src/A.hx')];
			final verdict: SplitVerdict = SplitApply.check('PAR-1', '[${line('NEW-1', 'src/A.hx')}]', queue(lines), tree(dir));
			Assert.same([], verdict.problems);
			Assert.same([], verdict.detail);
		});
	}

	/** One pending line per distinct file under `src`: no path is shared widely, so every overlap refuses. */
	private static function distinct(): Array<String> {
		return [ for (index in 0...OPEN_LINES) open('OPEN-$index', 'pending', 'src/F$index.hx') ];
	}

	private static function open(id: String, status: String, path: String, owner: String = ''): String {
		final owned: String = owner == '' ? '' : '    owner: $owner\n';
		return '  - id: $id\n    status: $status\n$owned    difficulty: 3\n    touches: [ $path ]\n    text: |-\n      open line';
	}

	/** A queue whose running line PAR-1 carries the parent's quote, then the given open lines. */
	private static function queue(opens: Array<String>): String {
		final head: Array<String> = [
			'tasks:',
			'  - id: PAR-1',
			'    status: running',
			'    difficulty: 9',
			'    touches: [ src/A.hx ]',
			'    text: |-',
			'      User: $QUOTES'
		];
		return head.concat(opens).join('\n') + '\n';
	}

	private static function line(id: String, touch: String = 'src'): String {
		return '{"id": "$id", "difficulty": 4, "touches": ["$touch"], "text": "$QUOTES"}';
	}

	private static function tree(dir: TempDir): String {
		if (!FileSystem.exists(dir.file('src'))) {
			FileSystem.createDirectory(dir.file('src'));
			File.saveContent(dir.file('src/A.hx'), '');
		}
		return dir.path;
	}

}
