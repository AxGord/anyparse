class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'${foo(a, b)} xxxxx, xxxxxxx/$c/xx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxx/xxxxxxxxxxxxxx xx\n'
			+ 'xxxxxxxxx xxxxxxx/xxxxxxxxxxxxxx xx, xxxxxxxxxxxxxx xxxxxxxxx\nxx\nxx xx\nxxxxxxx xxxxxxx xxxxx ${foo(a, b)}\n'
			+ 'xxxxxxxxxxxxxx xx xxxxxxxxx xxxxxxx, $name ${foo(a, b)} $name'
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
