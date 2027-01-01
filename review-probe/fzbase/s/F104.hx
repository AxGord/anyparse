class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxx xx xxx xxxxxxxxx xxxxxxx '
		+ 'xxxxxxxxxxxxxx\n'
		+ 'xxxxx xxxxxxxxxxxxxx xxx xxxxxxx xx\nxxxxx xxxxx xx\n'
		+ 'xx, xxxxx xxxxxxx xxxxxxxxx, xxxxxxxxxxxxxx xxxxxxxxx/xxx xxx '
		+ 'xxxxxxxxx\nxxx xxxxxxxxxxxxxx, xxxxxxxxx\n'
		+ 'xxxxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxxxx xxxxx '
		+ 'xxxxxxxxx, ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
