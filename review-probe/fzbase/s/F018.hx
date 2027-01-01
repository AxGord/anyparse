class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxxxxxx\nxx xxxxxxxxxxxxxx/xxxxx '
		+ 'xxxxx, $c xxxxxxx xxxxxxxxxxxxxx '
		+ 'xxxxxxxxx xxxxxxxxx\n'
		+ 'xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx '
		+ 'xxxxx $c xx $name, xx, xxx xxxxxxxxx '
		+ 'xxxxxxxxx/xxx xxx\n$c $name xxxxx xx '
		+ 'xxxxxxxxx xxxxxxxxx xxxxxxxxx\nxxx '
		+ '$name, $name xx/${foo(a, b)}, xxx '
		+ 'xxxxxxxxx, xxxxxxxxxxxxxx\nxxxxxxxxx '
		+ 'xx xxxxxxxxxxxxxx/xxxxxxxxx xxxxxxx\n'
		+ 'xx\nxxx xxxxx xx xxxxxxxxxxxxxx/xx '
		+ 'xxxxxxxxxxxxxx xxxxxxxxx '
		+ bar('a', 'b')
		+ 'xxx xx xxx/xxx\n'
		+ 'xxx xxx xxxxxxxxxxxxxx\nxxxxxxxxx '
		+ 'xxxxxxxxx\n$name xxxxxxxxxxxxxx xxxxx/');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
