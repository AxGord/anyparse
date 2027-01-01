class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'xxx xxx\nxxxxxxxxxxxxxx $c, xxxxxxxxx\nxxx\nxxxxxxx xxxxxxxxx\n'
					+ 'xxxxxxxxxxxxxx/xxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxx xx\nxxxxxxx, xxxxxxxxxxxxxx xxxxxxx xx xxxxx/xxxxxxx xxx $name'
					+ '/xxxxx/xxx $name xxxxxxxxxxxxxx, xxx\n$name, xxxxxxx $c/xxxxxxxxxxxxxx/xxxxxxxxx '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
