class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				return predField('elseIsCall', [
					bareArg(NODE, rule),
					{ name: CAP, type: macro : Int },
					{ name: SUM_MODE, type: macro : Int }
				], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'xx xx/xxxxxxx '
				+ 'xxxxxxxxxxxxxx '
				+ 'xxxxxxx xxxxxxx\nxxxxx xxxxx\n'
				+ 'xx xxxxxxxxxxxxxx $name'
				+ ', xxxxxxxxxxxxxx\n'
				+ 'xxx xxx xx xxx, xxx/xxxxx\n$c, xx, '
				+ 'xx ${foo(a, b)}\n${foo(a, b)}, xxx '
				+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx xx, '
				+ 'xxxxxxx xxxxxxxxxxxxxx\nxxxxx $name'
				+ ' xxxxxxxxxxxxxx/${foo(a, b)}, '); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
