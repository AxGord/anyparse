package unit.grammar.shell;

@:build(anyparse.macro.Build.buildWriter(anyparse.grammar.shell.ShellWord, anyparse.format.WriteOptions))
@:nullSafety(Strict) private class GeneratedShellWordWriter {}

@:build(anyparse.macro.Build.buildWriter(anyparse.grammar.shell.ShellList, anyparse.format.WriteOptions))
@:nullSafety(Strict) private class GeneratedShellListWriter {}

@:nullSafety(Strict) final class ShellGeneratedWriterTest extends Test {

	private static final OPTIONS: anyparse.format.WriteOptions = anyparse.format.text.SExprFormat.instance.defaultWriteOptions;

	@:pin('control')
	@:killer('M-SHELL-GENERATED-WRITER-BREAKS-DELIMITED-PARTS')
	public function testPreservesWordSpelling(): Void {
		final words: Array<String> = [
			"prefix'  literal $x \\  '\"${name:-$(printf '%s' \"$x\")} suffix\"$'\\n\\x41'",
			"\\ \\$\\\n$USER$9$?$-$${10}${v//\\//_}",
			"$((1 + (2 * $(n))))",
			"start<(cat \"$(file)\")>(cat >out)end",
			"`printf '%s' \\`echo\\``",
			"''\"\"$''"
		];
		for (word in words) Assert.equals(word, GeneratedShellWordWriter.write(ShellWordParser.parse(word), OPTIONS));
	}

	@:pin('control')
	@:killer('M-SHELL-GENERATED-WRITER-INSERTS-FIELD-SPACES')
	public function testPreservesLayoutAndComments(): Void {
		final scripts: Array<String> = [
			'',
			' \t# only a comment\r\n\r\n',
			'\t# lead\r\n\t!  printf "%s" foo\\\r\nbar;\t cat |&\r\n\t sed x &&\t echo yes & # tail\r\n'
		];
		for (script in scripts) Assert.equals(script, GeneratedShellListWriter.write(ShellListParser.parse(script), OPTIONS));
	}

	@:pin('control')
	@:killer('M-SHELL-GENERATED-WRITER-DROPS-BATCH')
	public function testPreservesDeferredBodies(): Void {
		final scripts: Array<String> = [
			"2<<FIRST cat {fd}<<- 'SECOND'; printf same # header\n\tfirst\nFIRST\n\t\tsecond\n \tspace\n\tSECOND\nnext",
			'cat <<EOF # header\r\nbody  \r\nEOF\r\n',
			'cat <<EOF |\r\nbody\r\nEOF\r\n\ttr a b'
		];
		for (script in scripts) Assert.equals(script, GeneratedShellListWriter.write(ShellListParser.parse(script), OPTIONS));
		final unfinished: String = 'cat <<EOF # header\nunfinished  ';
		final recovered: ShellList = cast ShellListRecovery.read(unfinished).value;
		Assert.equals(unfinished, GeneratedShellListWriter.write(recovered, OPTIONS));
	}

	@:pin('control')
	@:killer('M-SHELL-GENERATED-WRITER-SEPARATES-WORD-PARTS')
	public function testKeepsRepeatedWordPartsAdjacent(): Void {
		final word: String = "a''b";
		Assert.equals(word, GeneratedShellWordWriter.write(ShellWordParser.parse(word), OPTIONS));
	}

	@:pin('control')
	@:killer('M-SHELL-GENERATED-WRITER-TRIMS-CAPTURE')
	public function testKeepsCapturedTrailingWhitespace(): Void {
		final source: String = 'printf x \t\r\nprintf y \t';
		Assert.equals(source, GeneratedShellListWriter.write(ShellListParser.parse(source), OPTIONS));
	}

}
