class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				return predField('elseIsCall', [
					bareArg(NODE, rule),
					{ name: CAP, type: macro : Int },
					{ name: SUM_MODE, type: macro : Int }
				], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), '${name}xxxxxxxxxxxxxx/$c'
				+ ', xxxxx ${foo(a, b)} xxxxx\n'
				+ '$name xxxxxxx $name, '
				+ '${foo(a, b)}, $name, xxx $name'
				+ ' xxxxxxx\nxxxxxxxxxxxxxx xx '
				+ '$name xxx xxx xxxxxxxxxxxxxx, '
				+ '$c xx/xxxxxxxxxxxxxx $c\n'
				+ 'xx xxx\nxxx, xxxxxxxxxxxxxx, $c'
				+ '\n$name\nxxxxxxxxx/xx xxxxxxx '
				+ 'xx\nxx $name, ');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
