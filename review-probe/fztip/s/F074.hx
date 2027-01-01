class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'$name\n$name xxxxxxx/$c, xxxxx/xxxxxxxxx, xxx $name/xxxxxxxxx xxxxxxx ${foo(a, b)}, xxxxx, xxxxx\nxx ${foo(a, b)}, xxxxx $c '
			+ '$name/xxxxxxxxx ${foo(a, b)} ${foo(a, b)} $name\n$c $name xxx $c $name $name\nxx xx/xxxxxxx/$name\n'
			+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx/'
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
