class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xxxxx\nxxxxxxx\nxxxxxxxxxxxxxx, xxxxx, ${foo(a, b)} xxxxx\n'
					+ 'xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx, xxx xx\n'
					+ 'xxxxxxxxx xxx/xxxxxxxxx xx xxxxxxx xxxxx $c\nxxxxxxx xx, xxx\nxxxxx xxx, xxxxx\nxxxxxxxxx xxx\n'
					+ 'xxxxxxxxx xxxxxxx/xxxxxxxxxxxxxx $name xx xx\nxx xxxxxxx, xxx, $name xxxxxxx xxxxx\nxx\n'
					+ 'xxxxxxx xxxxxxxxx $name xxxxxxxxxxxxxx, xxxxxxxxxxxxxx\nxxx $c $name xxxxx xxxxxxxxxxxxxx, ';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
