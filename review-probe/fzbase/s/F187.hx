class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxxxx, xxx\nxxx xxxxxxxxx\n'
		+ 'xxx xxxxx xxxxxxxxx, xxx xxxxx '
		+ 'xxxxxxxxxxxxxx/$name'
		+ '\n$name/xxx, xxx xxxxxxxxxxxxxx\n$name'
		+ ' xxx, xxx xxxxxxxxx xxxxxxx xxxxxxx, xx '
		+ 'xxxxxxx/xxxxx, xxxxxxxxxxxxxx xx xxxxxxx '
		+ 'xxxxxxx $c/xxxxxxx\n'
		+ 'xxxxxxxxxxxxxx xx xxxxx xxxxxxxxxxxxxx, ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
