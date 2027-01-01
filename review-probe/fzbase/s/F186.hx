class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xxxxxxxxxxxxxx, $name xxxxxxxxxxxxxx\nxx, xxx $name xxxxx, xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxx ${foo(a, b)}'
					+ ', xxx xxx, xxxxx\nxx/xx xxxxxxx xxxxxxxxx xx, xxxxx xxxxx\nxxxxxxx xxxxxxxxxxxxxx xx ${foo(a, b)}'
					+ ' xx xxxxxxxxxxxxxx xxxxxxx, xxxxxxxxx ${foo(a, b)}, xxxxx/xxxxxxxxx\nxxx xx xx, ${foo(a, b)}'
					+ ' xx, xxxxxxxxxxxxxx, xxxxx/xxxxxxx xxxxxxxxx, xxxxxxxxxxxxxx xxx, xxxxxxx/xxxxxxxxxxxxxx\n$c\nxxxxx/xx '
				).then(() -> done(name), e -> fail(e, name));
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
