class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'$name, $c xxxxxxxxxxxxxx xxxxxxxxx/$name $c xxx $name/${foo(a, b)}\n${foo(a, b)} $name/xxxxxxxxx xxxxxxx $c xxx, xxxxxxx '
			+ '$name/xxxxxxx '
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
