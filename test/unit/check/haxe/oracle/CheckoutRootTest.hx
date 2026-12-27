package unit.check.haxe.oracle;

import anyparse.check.haxe.oracle.CheckoutRoot;

/** How `CheckoutRoot` keeps a path or a text naming one checkout's files for another. */
@:nullSafety(Strict) final class CheckoutRootTest extends Test {

	private static final HERE: String = '/checkouts/tree';
	private static final THERE: String = '/checkouts/other';

	public function testAPathUnderTheRootIsSpelledWithoutIt(): Void {
		final root: CheckoutRoot = new CheckoutRoot(HERE);
		Assert.equals('src/A.hx', root.relative('$HERE/src/A.hx'));
		Assert.equals('${HERE}2/A.hx', root.relative('${HERE}2/A.hx'), 'a sibling whose name starts alike is outside');
		Assert.equals('/std/Std.hx', root.relative('/std/Std.hx'));
	}

	public function testATextNamesTheCheckoutThatReadsIt(): Void {
		final kept: Null<String> = new CheckoutRoot(HERE).lift('$HERE/src/A.hx:3: see $HERE/b.json and /std/Std.hx');
		Assert.notNull(kept);
		Assert.equals('$THERE/src/A.hx:3: see $THERE/b.json and /std/Std.hx', kept == null ? null : new CheckoutRoot(THERE).lower(kept));
	}

	/** A text naming the root with no file after it, or a sibling that starts alike, cannot be given another root. */
	@:pin('control')
	@:killer('M-CHECKOUT-ROOT-BARE-NAME-LIFTED')
	public function testATextThatStillNamesTheRootIsNotKept(): Void {
		final root: CheckoutRoot = new CheckoutRoot(HERE);
		Assert.isNull(root.lift('no table in $HERE'));
		Assert.isNull(root.lift('$HERE/a.hx and ${HERE}2/b.hx'));
		Assert.isNull(root.lift('<<apq:checkout>>/a.hx'), 'a text that spells the mark itself would be read back as a path');
		Assert.equals('nothing named', root.lift('nothing named'));
	}

	/** A JSON Lines file names the root when any line does; one that cannot be searched counts as naming it. */
	public function testAFileIsSearchedForTheRoot(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree('checkoutroot', [
			{ name: 'named.jsonl', source: '{"n":1}\n{"path":"$HERE/a.hx"}\n' },
			{ name: 'other.jsonl', source: '{"n":1}\n{"path":"$THERE/a.hx"}\n' }
		]);
		final root: CheckoutRoot = new CheckoutRoot(HERE);
		Assert.isTrue(root.namedIn('$dir/named.jsonl'));
		Assert.isFalse(root.namedIn('$dir/other.jsonl'));
		Assert.isTrue(root.namedIn('$dir/absent.jsonl'), 'a file that cannot be read');
		Assert.isTrue(new CheckoutRoot('/checkouts/"tree"').namedIn('$dir/other.jsonl'), 'a root JSON spells with escapes');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

}
