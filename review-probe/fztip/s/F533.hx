class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'xxxxxxx\nxx xxxxxxx xxx $c, xxxxxxxxxxxxxx\nxxxxxxx xxxxxxxxxxxxxx $c'
					+ ', xxxxx, xxxxxxxxxxxxxx xxxxxxxxx xxx/xxxxxxxxxxxxxx xxxxxxxxx\n'
					+ bar('a', 'b')
					+ 'xxx/xxxxxxx $name xxxxx xxxxx, xxxxxxxxxxxxxx, ${foo(a, b)} xxxxxxxxxxxxxx xxx, xxxxx $name '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
