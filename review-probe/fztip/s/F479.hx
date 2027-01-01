class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xxxxxxx\nxxx, $c\nxxxxx/${foo(a, b)} xxxxxxx $name xx xxx, xxxxxxx xxxxxxx/xxxxxxxxxxxxxx\nxxxxxxxxx xxxxxxxxxxxxxx '
					+ '${foo(a, b)} $c\nxxx, xxxxxxx, xxxxxxxxx xxxxxxxxxxxxxx, xxxxxxxxxxxxxx '
				).then(() -> done(name), e -> fail(e, name));
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
