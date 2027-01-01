class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'xxxxxxxxx xx\nxxxxxxxxxxxxxx xxxxx\nxxxxxxxxx xxxxxxx xxxxx $c $name xxxxxxxxxxxxxx/xx ${foo(a, b)} $name'
					+ '/xxxxxxx xxxxxxxxx xxx xxxxxxxxx xxxxxxx, xxxxxxx xxxxxxx, $name\n$name '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
