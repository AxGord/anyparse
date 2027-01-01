class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'xxxxx xxxxx, xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx\n'
					+ 'xxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx xx/xx xxxxx/xx xxx xxxxxxxxxxxxxx, '
					+ bar('a', 'b')
					+ 'xxxxxxxxx/xxx xx\nxx xxx $name xxxxx xx xx\nxxx xxxxxxxxx xxx xxxxxxxxxxxxxx xxxxx, $c xxxxxxx '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
