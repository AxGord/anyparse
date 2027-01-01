class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxxxxxx xxxxxxx $name\nxxxxxxxxx, xxxxxxxxxxxxxx xxxxx xxxxxxxxx $c'
						+ ' xxx xxxxxxxxxxxxxx xxxxxxx/xxxxxxxxxxxxxx, xx xxxxxxx\n$c/xxx/xxxxxxxxx, xxxxxxxxx xxxxxxx xxxxxxxxx xxxxx '
						+ 'xxxxx/xx xxx, xxxxxxx\nxxxxxxxxxxxxxx xx xxxxxxxxxxxxxx, xxxxx, xxxxxxxxxxxxxx/${foo(a, b)}, '
				];
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
