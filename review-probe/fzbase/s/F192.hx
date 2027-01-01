class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxxxxxxxx, xxxxxxxxxxxxxx/xxxxxxx xx xxxxxxxxx xx xx\nxx\n'
						+ 'xxxxx/xxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxx/xxxxx xx xxxxx xxxxxxxxxxxxxx xxxxxxxxx/xxxxxxxxxxxxxx '
						+ 'xx/xxxxx xxxxxxxxx xxx xxxxxxxxxxxxxx xx xxxxxxxxx xxxxxxx xxxxx\nxxxxxxx xxx, xxxxxxxxx\nxxxxx/'
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
