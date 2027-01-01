class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'xx xxxxx xxxxxxx xx xxxxxxx/xxxxx, xx xxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxx xxxxxxx xxxxx xxx xx, xxxxxxxxx xxx\n'
					+ 'xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xx xxxxxxx, xxx xxxxxxx, xxxxxxx xxxxxxxxxxxxxx xxxxxxx/xx, xxx xxxxxxx xxxxxxx '
					+ 'xxxxxxx xxxxx, xxxxxxxxx xxxxxxx xxxxxxxxx/xx\nxxx\nxxx xxxxx/xx xxxxxxx xxxxxxxxx\nxxxxxxx xxx xxxxxxxxx\n'
					+ 'xxx xxxxx/xx/xxxxxxxxx xxxxxxxxxxxxxx/xxxxx xxx xxxxxxxxxxxxxx xxx '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
