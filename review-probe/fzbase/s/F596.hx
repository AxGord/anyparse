class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xxxxxxxxxxxxxx xxxxx $c/$c $name $c/xxxxx $c\nxxxxxxx/xxxxxxx xxxxxxxxxxxxxx $c xxxxx, xxxxxxx, $c, $name, xxx, $name '
			+ '${foo(a, b)} '
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
