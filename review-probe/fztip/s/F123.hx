class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'xxxxx xxxxxxx/xxx xxxxxxx xxxxxxx $name xxx xx xxxxx xxxxxxx, xxxxxxxxxxxxxx\n$name, $c, ${foo(a, b)}'
					+ ', xxxxx xxxxxxxxxxxxxx $c xxx xxxxxxxxx xxxxx xxxxxxx xx xxx xxxxxxxxx/xx $name'
					+ ' xxxxx xx xxx, xx xxxxxxxxx xxxxxxxxx ${foo(a, b)} xx xxxxx xxxxxxx, xxxxxxx xxx xx xxxxxxx, xxxxxxxxx\n'
					+ 'xx, xxxxxxxxx $name $name, xxxxxxxxx, xxxxxxx\n${foo(a, b)} xxxxxxxxx xxx xxxxxxx xxxxx xxxxxxxxxxxxxx xx, '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
