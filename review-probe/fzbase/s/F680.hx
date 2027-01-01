class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxx\nxxxxxxxxxxxxxx/xxxxx, xxxxxxxxx xxx\nxxx, xxxxx xx xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx\n'
						+ 'xxxxx/xxx/xx/xxxxxxx xxxxxxxxxxxxxx xx xx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxxxxxx '
						+ 'xxxxxxx\nxxx xxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx xxxxx '
						+ bar('a', 'b')
						+ '${foo(a, b)}/xxxxxxxxxxxxxx, xxxxxxxxx xx xx xxxxxxxxxxxxxx/xxxxxxxxx\nxxxxx xxx xxxxxxx xxxxxxxxxxxxxx '
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
