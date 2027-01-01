class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h('xxx xxxxx\nxxx xxxxxxx xxxxxxxxx, xx xxxxxxxxx\nxx xxxxxxxxx, xxxxxxxxxxxxxx\nxxx xxxxxxxxxxxxxx xxxxxxxxx, xxxxxxxxx xxxxxxxxxxxxxx xxx, xxxxxxxxxxxxxx\nxxxxxxx xxxxxxxxx/xxxxxxx/xxxxxxxxx, xxx\nxxxxxxxxx/xxx, xxx xxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxx xxx xxxxxxxxxxxxxx ').then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
