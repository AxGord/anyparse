package unit.dev;

import dev.AddedLines;

/** `dev.AddedLines.parse` over a hand-written `--no-prefix -U0` diff: each added line at its file and new-side line. */
@:nullSafety(Strict) final class AddedLinesTest extends Test {

	/**
	 * Two hunks of one file, a deletion between them, a deleted file, and a file whose name holds a space (its header
	 * ends in a tab).
	 */
	private static final DIFF: String = [
		'diff --git a.txt a.txt',
		'index 1111111..2222222 100644',
		'--- a.txt',
		'+++ a.txt',
		'@@ -1,0 +2,2 @@',
		'+one',
		'+two',
		'@@ -5 +6,0 @@',
		'-gone',
		'@@ -9 +8 @@',
		'-old',
		'+new',
		'diff --git gone.txt gone.txt',
		'deleted file mode 100644',
		'--- gone.txt',
		'+++ /dev/null',
		'@@ -1 +0,0 @@',
		'-x',
		'diff --git with space.txt with space.txt',
		'--- /dev/null',
		'+++ with space.txt\t',
		'@@ -0,0 +1 @@',
		'+s',
		''
	].join('\n');

	@:pin('control')
	@:killer('M-ADDED-LINES-HUNK-START')
	public function testEachAddedLineIsPlacedAtItsFileAndLine(): Void {
		Assert.same([
			{ path: 'a.txt', line: 2, text: 'one' },
			{ path: 'a.txt', line: 3, text: 'two' },
			{ path: 'a.txt', line: 8, text: 'new' },
			{ path: 'with space.txt', line: 1, text: 's' }
		], AddedLines.parse(DIFF));
	}

	/** Inside a hunk a `+` line is an added line whatever follows the plus, a header spelling included. */
	@:pin('control')
	@:killer('M-ADDED-LINES-HEADER-IN-HUNK')
	public function testAnAddedLineThatLooksLikeAHeaderIsAddedText(): Void {
		final diff: String = [
			'diff --git a.txt a.txt',
			'--- a.txt',
			'+++ a.txt',
			'@@ -1 +1,2 @@',
			'-x',
			'+++ y',
			'+z',
			''
		].join('\n');
		Assert.same([{ path: 'a.txt', line: 1, text: '++ y' }, { path: 'a.txt', line: 2, text: 'z' }], AddedLines.parse(diff));
	}

	public function testAQuotedHeaderNameIsUnquoted(): Void {
		final diff: String = [
			'diff --git "a\\"b.txt" "a\\"b.txt"',
			'--- /dev/null',
			'+++ "a\\"b.txt"',
			'@@ -0,0 +1 @@',
			'+q',
			''
		].join('\n');
		Assert.same([{ path: 'a"b.txt', line: 1, text: 'q' }], AddedLines.parse(diff));
	}

}
