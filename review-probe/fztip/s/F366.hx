class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xxxxxxxxx, xxxxxxxxxxxxxx xxxxxxxxx/xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx xx/xxx xxxxx xxxxxxxxxxxxxx xxxxxxxxx, '
					+ 'xxxxxxxxx/$name'
				).then(() -> done(name), e -> fail(e, name));
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
