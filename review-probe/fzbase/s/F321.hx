class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xx xxxxxxx xxxxxxxxxxxxxx/xxxxxxxxx '
		+ 'xxxxxxxxxxxxxx xxxxx xxxxxxx '
		+ 'xx/xxxxxxxxx xxxxx xxxxxxxxx '
		+ 'xxxxxxxxx xxxxxxxxx xxxxxxxxx xx, '
		+ 'xxxxx/xxxxxxxxx xxxxxxxxxxxxxx '
		+ 'xxxxxxxxxxxxxx xxx, '
		+ 'xxxxxxxxxxxxxx/xxx xxxxxxxxxxxxxx '
		+ 'xxxxxxx/xxxxx xx, xxx, '
		+ 'xxxxxxxxxxxxxx\nxxx xxxxxxxxx\n'
		+ 'xxxxxxxxxxxxxx xxx/xxxxx, xxxxx '
		+ 'xxxxxxxxx/xxxxx, xxxxxxxxx '
		+ 'xxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx '
		+ 'xxxxx/xxxxxxx xx xxxxxxx\n'
		+ 'xxxxxxxxx xxxxxxx '
		+ bar('a', 'b')
		+ 'xxx xxxxxxx, xxxxxxxxx xxxxxxx '
		+ '${foo(a, b)} xxxxxxxxx\n$name $name'
		+ ' xxxxxxxxxxxxxx, xxxxx/');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
