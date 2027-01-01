class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h('xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xx/xx\nxxxxxxxxx, xxxxxxxxxxxxxx, xxxxx xxxxxxx, xxxxx/xxxxxxx/xxx\nxxxxx xxxxxxxxxxxxxx/')
			.then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
