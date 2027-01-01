class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), '$c\nxxxxxxxxx/xxxxxxxxxxxxxx/$c'
		+ ' xxxxx/xxxxx $name/xxxxxxxxx $name, $name'
		+ '\n$name xxx/xxx xxxxxxxxxxxxxx '
		+ 'xxxxxxxxxxxxxx xxxxx, ${foo(a, b)}, '
		+ '${foo(a, b)} ${foo(a, b)} xxxxxxxxx $name'
		+ ' xxxxxxxxxxxxxx/$name ${foo(a, b)}'
		+ ' xxxxxxxxxxxxxx\nxxxxxxxxx $name '
		+ bar('a', 'b')); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
