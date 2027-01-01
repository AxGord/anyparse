class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'$c, $name, $name\n$name xxxxxxxxxxxxxx ${foo(a, b)} ${foo(a, b)} xxxxxxxxxxxxxx\n$name, xxxxxxx $c $name xx xxxxx xxxxxxx '
			+ '$name, '
			+ bar('a', 'b')
			+ 'xxxxx xxxxxxx xxxxxxxxx $name\nxxxxx $c xxxxxxxxxxxxxx xxxxx, ${foo(a, b)} xxx\n$name\n'
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
