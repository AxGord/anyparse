class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				return predField('elseIsCall', [
					bareArg(NODE, rule),
					{ name: CAP, type: macro : Int },
					{ name: SUM_MODE, type: macro : Int }
				], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxxxx xxxxx xxx $name'
				+ ' xxx\nxxx\n'
				+ 'xxxxxxx xxxxxxxxxxxxxx '
				+ 'xx/xxxxxxxxxxxxxx/xxxxx xxx '
				+ 'xxxxxxxxxxxxxx xx xxxxxxx\n'
				+ 'xxx, xx/xxxxxxxxxxxxxx/');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
