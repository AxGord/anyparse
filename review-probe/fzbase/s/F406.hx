class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				return predField('elseIsCall', [
					bareArg(NODE, rule),
					{ name: CAP, type: macro : Int },
					{ name: SUM_MODE, type: macro : Int }
				], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxx\nxxxxx/xxxxxxxxx\n'
				+ 'xxxxxxx xx\nxxxxx '
				+ 'xx/xxxxxxxxxxxxxx xxxxxxx\n'
				+ 'xxxxxxxxx/xx xxxxxxx xxx\n'
				+ 'xxxxxxxxx xxxxxxxxx, '
				+ 'xxxxxxxxxxxxxx xxxxx\nxxxxx '
				+ 'xxxxxxxxxxxxxx xxx xx xxxxx '
				+ 'xxx\nxxxxx xx xxxxxxxxx '
				+ 'xxxxxxx\nxxxxxxxxx xxx\n'
				+ 'xxxxxxx, xxxxxxxxx xxxxxxxxx xx\nxxxxx/xxxxxxx\n'); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
