class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xxxxxxxxx\nxxxxxxxxxxxxxx\n'
		+ 'xxxxx xxxxxxx xxx/xxxxxxxxxxxxxx xx xxxxx, xxx xxxxxxxxx\n'
		+ 'xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx/xxxxxxxxxxxxxx, xx\n'
		+ 'xxxxxxxxx xxx xxxxx, xxx xxxxxxxxx/'
		+ bar('a', 'b')
		+ 'xxxxxxxxxxxxxx $name ${foo(a, b)}'
		+ '/xxxxxxxxxxxxxx $name/$c'
		+ ', xxxxx, xx xxx/xxxxxxx/xxxxxxxxx/');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
