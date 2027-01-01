class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), '${foo(a, b)}, xxxxxxxxx, '
		+ '${foo(a, b)} xxx $name'
		+ ', xxxxxxxxxxxxxx ${foo(a, b)}, '
		+ 'xxxxxxxxxxxxxx, $name, xxxxxxx xx\n'
		+ 'xxxxxxxxxxxxxx xxxxx ${foo(a, b)} '
		+ 'xxx\n$c, xxxxx xxxxx/$c xxxxx\n$name'); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
