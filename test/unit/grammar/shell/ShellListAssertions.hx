package unit.grammar.shell;

/** The one answer to "how does a shell-list test assert complete, byte-exact round trips through both readers?" */
@:nullSafety(Strict) final class ShellListAssertions {

	public static function roundTrip(source: String, ?expectedClosers: Array<String>, ?errorStart: Int): Array<ShellList> {
		final fast: ShellList = ShellListParser.parse(source);
		Assert.equals(source, ShellListWriter.write(fast, ShellWordFormat.WRITE_OPTIONS));
		final tolerant = ShellListRecovery.read(source); // noqa: explicit-local-type
		Assert.same(expectedClosers ?? [], tolerant.errors.map(error -> error.expected));
		for (error in tolerant.errors) {
			Assert.equals(errorStart ?? source.length, error.span.from);
			Assert.equals(source.length, error.span.to);
		}
		Assert.equals(0, tolerant.span.from);
		Assert.equals(source.length, tolerant.span.to);
		final recovered: ShellList = cast tolerant.value;
		Assert.equals(source, ShellListWriter.write(recovered, ShellWordFormat.WRITE_OPTIONS));
		return [fast, recovered];
	}

}
