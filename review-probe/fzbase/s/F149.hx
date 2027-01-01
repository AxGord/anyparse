class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xxxxxxxxx, ${foo(a, b)} xxxxxxxxx\nxx xxxxxxx $name ${foo(a, b)} xxx, xxxxxxx xxxxxxxxx/$name\nxxxxx, ${foo(a, b)}/xxx\n'
			+ 'xxxxxxx $name '
			+ bar('a', 'b')
			+ 'xxxxxxxxxxxxxx/xx, xxxxxxxxxxxxxx xxxxxxxxxxxxxx, $name/xxxxxxxxx\nxxxxxxx xx $c\nxxxxx/'
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
