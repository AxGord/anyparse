class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xxxxxxx\nxxxxx ${foo(a, b)}, xxxxx xxx xxxxxxxxx xxxxxxx xxx '
					+ bar('a', 'b')
					+ 'xxxxx xx, xxxxx xxxxxxxxx/xxxxx xxxxxxx, xxxxx/xxxxx xxxxx ${foo(a, b)}\n$c, xxx/xx/${name}, ';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
