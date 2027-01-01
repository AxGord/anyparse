class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'${name}xxx xxx xxxxxxxxxxxxxx xxxxxxx xxxxx, xxxxxxx/xxxxx xxx xx\n'
					+ 'xx/xxxxxxxxx xxxxx xxxxx xxxxxxx xxxxx xx, xx xxx xxxxxxx xx xx, '
				).then(() -> done(name), e -> fail(e, name));
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
