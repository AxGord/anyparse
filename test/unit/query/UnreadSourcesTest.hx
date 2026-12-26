package unit.query;

import anyparse.query.UnreadSources;

/** `UnreadSources`: which project source the run did not read spells a name as a whole word, asked name by name over one read. */
@:nullSafety(Strict) class UnreadSourcesTest extends Test {

	@:pin('control')
	@:killer('M-UNREAD-SUBSTRING-MENTION')
	public function testOnlyAWholeWordNamesTheDeclaration(): Void {
		final unread: UnreadSources = new UnreadSources(() -> [
			{ file: 'tools/A.hx', source: 'class A { var cfgPath:Int; }' },
			{ file: 'tools/B.hx', source: 'class B { function f(o:Base) o.cfg = 1; }' }
		]);
		Assert.equals('tools/B.hx', unread.naming(['cfg'])?.file);
		Assert.isNull(unread.naming(['Path']));
	}

	/** The answer names the word found, so a finding listing several says which one an outside file uses. */
	public function testTheFirstSpelledNameIsTheAnswer(): Void {
		final unread: UnreadSources = new UnreadSources(() -> [{ file: 'tools/A.hx', source: 'get_level()' }]);
		final found: Null<UnreadMention> = unread.naming(['_level', 'get_level']);
		Assert.equals('get_level', found?.name);
		Assert.isNull(unread.naming([]));
	}

	@:pin('control')
	@:killer('M-UNREAD-READ-PER-NAME')
	public function testTheProjectIsReadOnceAndOnlyWhenAsked(): Void {
		var reads: Int = 0;
		final unread: UnreadSources = new UnreadSources(() -> {
			reads++;
			return [];
		});
		Assert.equals(0, reads);
		Assert.isNull(unread.naming(['a']));
		Assert.isNull(unread.naming(['b', 'a']));
		Assert.equals(1, reads);
	}

}
