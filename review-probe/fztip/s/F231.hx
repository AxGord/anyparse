class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'xxxxxxx, xx, xxx xx xxx xxxxxxxxxxxxxx/xxxxxxxxx xx xx/xxxxxxxxxxxxxx xxxxxxx, xxxxxxxxxxxxxx xxxxxxx xxxxxxxxx xx '
					+ '$name xx '
					+ bar('a', 'b'),
					name, a
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
