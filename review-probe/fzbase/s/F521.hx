class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxxxx xxxxxxxxx xxxxxxxxxxxxxx '
		+ 'xxx\n'
		+ 'xxxxxxxxxxxxxx/xxx xxxxxxxxxxxxxx\nxxxxx '
		+ 'xxx/xxxxxxxxx, xxxxxxx xxxxxxxxxxxxxx xx/xxxxxxx/');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
