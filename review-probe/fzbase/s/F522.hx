class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				return predField('elseIsCall', [
					bareArg(NODE, rule),
					{ name: CAP, type: macro : Int },
					{ name: SUM_MODE, type: macro : Int }
				], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxxxxxx, xxxxx xxxxx\n'
				+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx '
				+ 'xxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx '
				+ 'xxxxxxx\nxxx, xxx xxxxxxxxx xxxxxxxxx '
				+ 'xxxxx/xxxxxxxxxxxxxx\nxxx '
				+ 'xxxxx\nxx/xxxxxxx/xxx xxxxxxxxx '
				+ 'xxxxxxxxxxxxxx xxx xxxxx xx xxx '
				+ 'xxxxxxxxx/xxxxxxx xx xxxxxxx '
				+ 'xxx xxx xxxxxxx\nxxxxxxx '
				+ 'xxxxxxx xxx xxxxxxxxxxxxxx xxx '
				+ 'xxxxxxxxxxxxxx, xx xxxxxxx '
				+ 'xxxxxxxxx, '
				+ 'xxxxxxxxxxxxxx/xxxxxxx xxxxxxx '
				+ 'xxxxxxx/xxxxx/xxxxxxx xxxxx/');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
