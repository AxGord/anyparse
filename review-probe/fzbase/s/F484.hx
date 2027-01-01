class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxxxxxxxx, xxxxx xx xxxxx\nxxxxxxxxx xxx xxxxxxxxx xxxxxxxxxxxxxx/xx, xxxxx xx xxxxx xx xxxxxxx xxxxxxxxxxxxxx '
						+ 'xxxxxxx xxx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx\nxxxxxxxxx xxxxxxxxx, xx, xxx xxx xx\n'
						+ 'xxxxxxxxx xxxxxxxxxxxxxx xxx/xxxxxxxxx xxxxx xxx, xxxxxxx xxxxxxxxx\nxxx, xxx\nxxxxxxx xxxxxxxxx xxxxxxx, xxx '
						+ 'xxxxxxx xxxxxxxxx\nxxxxxxx xxx/xxxxx xx/xxx xxxxxxxxx xxxxxxxxx xxxxxxx xxxxx xxxxxxx '
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
