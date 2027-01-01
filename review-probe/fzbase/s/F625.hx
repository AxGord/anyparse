class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				return predField('elseIsCall', [
					bareArg(NODE, rule),
					{ name: CAP, type: macro : Int },
					{ name: SUM_MODE, type: macro : Int }
				], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxxxxxxxxxxx xxxxxxx '
				+ 'xxxxxxxxxxxxxx\n'
				+ 'xxxxxxxxxxxxxx/xx xx xxxxx '
				+ 'xxxxxxxxx, xx xxx\n'
				+ 'xxxxx/xxxxxxxxx xxxxxxxxx\n'
				+ 'xxxxxxx xxxxxxx '
				+ bar('a', 'b')
				+ 'xxxxxxxxxxxxxx xxxxxxx '
				+ foo(a, b)
				+ ' xxx, xx/xxxxxxxxx xx, xxx, '
				+ 'xxxxxxx $c xxxxxxxxx, xxxxxxxxx '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
