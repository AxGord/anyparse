class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx $name'
		+ ' xxxxxxx xxxxxxx\nxxxxxxx $c/xxx, $name'
		+ ' xx, xxxxxxxxxxxxxx xxx/xxxxxxx '
		+ 'xxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx/'
		+ bar('a', 'b'));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
