class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'xxxxxxx xx\nxxxxxxxxxxxxxx xxxxx\n'
					+ 'xxx xxxxxxx, xxxxx/xxxxxxx xxxxxxx xx xxxxxxx xx xxxxxxxxxxxxxx xxxxxxxxx, xxxxxxx xxx/xxx/xxxxxxxxxxxxxx, ',
					name, a
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
