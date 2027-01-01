class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxx xx\nxxxxx\nxxxxxxxxx\nxx\n'
		+ 'xxxxx xxxxxxxxxxxxxx xxxxx xxx xx xxxxx xxx xxxxx xxx\n'
		+ 'xxxxxxx xxxxxxxxx, xxxxxxxxxxxxxx ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
