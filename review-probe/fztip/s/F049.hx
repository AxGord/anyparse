class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xxxxx $c xxxxxxxxx\n${foo(a, b)} $c xxxxxxxxxxxxxx ${foo(a, b)}/xxxxxxxxxxxxxx xxxxxxxxx, ${name} xxxxxxx xxxxx/'
			+ bar('a', 'b')
			+ 'xx ${foo(a, b)} xxx, xx, xx $c xx xxxxxxx xxxxxxxxxxxxxx $c/xx\nxx\nxxx, xx ${name}, ${name}\n'
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
