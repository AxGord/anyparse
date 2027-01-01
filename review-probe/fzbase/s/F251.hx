class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), '$c xxxxxxxxxxxxxx xxx/xxx xxx '
		+ 'xxxxxxxxx/xxxxxxxxx xxx '
		+ 'xxx/xxx/xxxxxxxxx, xxxxx xxxxxxxxx\n'
		+ 'xxx xxxxxxxxxxxxxx, xxxxxxxxx xxxxx\n'
		+ 'xxxxxxx/xxxxxxxxxxxxxx/$name/'
		+ '${foo(a, b)} xxxxxxx\n');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
