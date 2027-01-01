class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxx\nxxxxxxxxxxxxxx, xxxxxxxxx xx '
		+ 'xxxxxxxxxxxxxx, xxxxxxxxx xxxxxxxxxxxxxx '
		+ 'xxxxxxxxx xxxxxxxxx xxxxxxx\n'
		+ 'xxxxxxxxx xxx xxxxxxxxx xx xxxxxxxxx '
		+ 'xxxxxxx\nxxxxxxx xx\nxxx, xxxxxxxxx xxx\n'
		+ 'xxxxxxxxxxxxxx/xxxxxxxxxxxxxx, xx xxxxxxx '
		+ 'xxxxxxx, xxxxxxxxx\nxxxxxxxxx, xxxxxxxxx '
		+ bar('a', 'b')
		+ 'xxxxxxx ${foo(a, b)} xxxxxxx $c $c'
		+ ' xxxxxxx xx\nxxxxxxxxx xx, xxx\n'
		+ 'xxxxxxx xxxxxxx xxxxxxx, ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
