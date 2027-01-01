class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xxxxxxxxx xxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xx\nxxxxx xxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxx xx xx\n'
					+ 'xxxxxxxxx, xxxxxxxxx, xxx xx xxx/xx xx xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxx '
					+ 'xxxxxxxxx xxxxxxxxx xxx xxxxxxxxxxxxxx xx\n'
				).then(() -> done(name), e -> fail(e, name));
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
