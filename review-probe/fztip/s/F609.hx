class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xxxxx, xxxxxxx $name xxx\nxx $c/xxxxx xxxxxxx/xx xxxxxxxxx xxxxxxxxx $c\nxxx, xxxxxxx/${foo(a, b)}'
					+ '/xxxxxxx xxxxx xxxxx\nxxxxxxx\nxxxxxxx xxxxx, xxxxx xxxxxxx\n$name $c ${foo(a, b)}, xxxxxxxxx $name'
					+ ' xxxxxxxxx, xx xxxxxxx xxxxx\nxxxxxxxxxxxxxx xx xxx, xxxxxxxxxxxxxx xx\nxxxxxxx xxxxxxx xxxxxxxxx xxxxxxxxx\n$c'
					+ ' xxxxxxxxxxxxxx, xxxxx $name xx xxxxxxxxxxxxxx xxxxxxxxx xxxxx xxxxxxxxxxxxxx xx xx, $name';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
