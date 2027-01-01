class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxx\nxxxxxxxxxxxxxx\n'
		+ 'xxxxxxxxxxxxxx xxx\n$c xxxxx xxxxx $name'
		+ '/xxxxxxx ${foo(a, b)}'
		+ ' xxxxxxxxx xxxxxxx xxxxxxxxx '
		+ 'xxxxxxxxxxxxxx xx $c xx xxxxxxxxx $name'
		+ '/xxx $c xxxxxxxxxxxxxx, xx, xx xx, $name'
		+ ' xxxxxxxxxxxxxx, xxxxxxx/xxxxxxx $c, '
		+ '${foo(a, b)} xxxxxxxxx\nxxxxx $name, '
		+ '${foo(a, b)} xx\nxx xxxxxxxxxxxxxx, $c'
		+ ' xxxxxxxxxxxxxx $c xxxxxxxxxxxxxx\n'
		+ 'xx xxxxxxxxxxxxxx xxxxx xx, xxx\n$c'
		+ ' xx/xxx, xxxxxxx xxxxx, '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
