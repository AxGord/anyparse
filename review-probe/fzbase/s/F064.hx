class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxx\nxxx\n'
		+ 'xxxxxxxxx xx xx xxx/xxxxxxxxxxxxxx xx xxx xxxxxxx xxxxx, xxxxxxxxxxxxxx xxx, xxx/xxxxx/xxx/xxxxxxx xxxxxxxxxxxxxx\n'
		+ 'xxxxx/xx xxxxx, xxxxxxxxx, xxx xx xxx '
		+ 'xxx, xx xxx xxxxxxx/xxxxxxxxx\nxxx\n'
		+ 'xxxxxxxxxxxxxx xxxxxxx/xx xxx/xx, '
		+ 'xxxxx/xxxxxxxxxxxxxx, xxxxxxx '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
