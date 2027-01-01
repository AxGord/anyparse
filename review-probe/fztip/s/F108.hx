class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxxxx xxx\nxxxxx\nxxxxx/xx xxxxxxxxx xxxxx/xx xxx/xxxxxxxxx xxxxxxxxx xxxxxxxxx\n'
						+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxx '
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
