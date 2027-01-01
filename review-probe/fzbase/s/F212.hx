class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'${name}xxxxxxxxxxxxxx xxxxx xxx, xxxxxxx xxxxxxxxxxxxxx xx/xxxxxxxxx xxx xxxxx xxx xxx xxxxxxxxxxxxxx/xx, xxxxx '
			+ 'xxxxxxxxxxxxxx, xxxxx xxxxxxx xxxxxxxxxxxxxx xxx xxxxx xxxxxxxxxxxxxx\nxxxxxxxxx '
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
