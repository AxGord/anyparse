class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxxxxxx xxxxx/$c'
		+ ' xxxxx/xxxxx xxxxxxx, xxxxxxx xxxxxxx xxxxxxxxxxxxxx, xxx '
		+ 'xxxxxxxxxxxxxx xxxxxxxxx $name xxx, '
		+ '${foo(a, b)} xxxxxxxxxxxxxx xx, '
		+ 'xxxxxxx/$name, xxxxxxxxx xxxxx '
		+ 'xxxxxxxxxxxxxx xxxxx xxxxx '
		+ 'xxxxxxxxxxxxxx xxx/${foo(a, b)}'
		+ ', xxxxxxxxxxxxxx xxxxxxxxx '
		+ bar('a', 'b')
		+ '${foo(a, b)}, xx\nxx/xxxxx '
		+ 'xxxxxxxxx xxx xx\nxx xx\nxxxxxxxxx, '
		+ 'xxxxxxxxxxxxxx xxxxxxx/$c\n'); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
