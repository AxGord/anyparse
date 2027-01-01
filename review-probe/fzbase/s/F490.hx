class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xxxxxxx/${foo(a, b)} xxxxxxxxx xxx\nxx\n$name, xxx/xx xxxxxxxxxxxxxx\nxxxxxxx/xxxxxxx xxx/xxxxx xxxxx $c'
			+ ' xxxxxxxxxxxxxx xxxxxxxxxxxxxx $name'
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
