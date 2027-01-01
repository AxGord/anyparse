class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xxxxxxx $name xxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx/$name\n$c xx xxxxxxxxxxxxxx xxxxxxx/$name xxxxxxxxxxxxxx\nxxx\n'
					+ '$c xx xxxxx, xxxxx $name'
				).then(() -> done(name), e -> fail(e, name));
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
