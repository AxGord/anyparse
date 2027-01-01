class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxxxxxxxx/xxxxxxx, xxxxxxxxx, xxxxxxxxxxxxxx xx xxxxx\nxxxxxxx\n'
						+ 'xxx xxxxx xxxxx xxxxxxx xxxxxxxxx xxxxx/xxxxxxxxxxxxxx\nxxxxxxx xxxxx xxxxxxx, xxxxxxxxxxxxxx/xx/xxxxxxx/xxxxx '
						+ 'xxxxxxxxx xxxxxxxxx xxxxxxx, xxxxx xxxxx/xxx/xxxxxxxxx/xx xxxxxxxxxxxxxx xxxxxxxxx xxx '
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
