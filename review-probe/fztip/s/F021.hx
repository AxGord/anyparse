class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'${name}xxxxxxxxxxxxxx xxxxxxx\nxxxxxxxxx $c xxxxxxxxxxxxxx xxxxx xxxxxxxxx xxx\n'
					+ 'xxxxxxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx xxx xx xxxxxxx $name xxxxxxx\nxxxxxxxxxxxxxx xxx '
					+ 'xxxxxxx xxxxxxx\nxxxxxxxxxxxxxx\nxxx\nxxxxxxxxxxxxxx\nxxx\nxx xxxxx\nxxxxxxx xxxxxxxxxxxxxx\nxxxxx/xxxxxxx xxxxxxx, '
					+ 'xxx\nxx xx xxx xxx, xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xxxxxxxxx xxxxxxx xxx xx\nxxxxx\n$name ',
					name, a
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
