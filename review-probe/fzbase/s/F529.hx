class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), '${name}xxxxxxx xx\n$name'
		+ ' xxxxx xxx xx, '
		+ 'xxxxxxxxxxxxxx/xxxxxxxxxxxxxx\nxx xxx '
		+ '${foo(a, b)}\nxxxxxxxxx xx, xxxxxxxxx\n'
		+ 'xx xxxxxxxxx/$name/xxxxxxx xxxxxxx, xxxxxxx/'
		+ '${foo(a, b)} xx xxxxx xxx, $name/$name'
		+ ' xxxxx/xxxxx xxx/xxxxxxx, $name'
		+ ' xxxxxxxxxxxxxx xx, xxx xxx/xx xxxxxxxxx\n'
		+ 'xxxxx\nxxxxxxxxxxxxxx/xxxxxxxxxxxxxx\n'
		+ '${foo(a, b)}\nxxxxx xxxxxxxxx, $name'
		+ ' xxx xxxxxxxxx\n'
		+ 'xxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxx ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
