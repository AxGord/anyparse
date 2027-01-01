class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxxxxxx xxxxxxx xx\nxxxxxxxxxxxxxx/xxxxxxxxxxxxxx\n'
						+ 'xxxxxxx xxx xxxxxxxxxxxxxx/xxx, xx xxxxx xxxxxxxxx xxxxxxx/xx xxxxxxx xxxxxxxxxxxxxx xxxxxxx, xxxxxxx xxxxxxx '
						+ 'xxxxxxxxx, xxxxxxxxxxxxxx, xxx xxxxxxx xxxxx\nxxxxxxxxx xxxxxxxxxxxxxx xxx xx\nxxxxxxxxxxxxxx xxxxxxx '
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
