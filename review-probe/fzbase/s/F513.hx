class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'${foo(a, b)}, $name xxxxxxx/xxxxxxxxxxxxxx\n$name $name xx, xxxxxxxxx $c'
			+ ' xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xxxxx xxxxx xxxxxxxxxxxxxx\n$name'
		).then(() -> done(name), e -> fail(e, name)); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
