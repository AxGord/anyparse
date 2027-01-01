class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xxxxxxx, xxxxxxxxxxxxxx $c xx xxxxx/xxxxxxxxx/xxxxxxxxx xxx xxxxx, ${foo(a, b)}'
					+ ' xxx/xxx xxxxxxxxx xxxxxxxxxxxxxx, xx\nxxxxxxxxx/'
				).then(() -> done(name), e -> fail(e, name));
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
