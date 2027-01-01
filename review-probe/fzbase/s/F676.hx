class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h('xxxxxxxxxxxxxx xxx/xxxxxxx\nxxxxx/xxx xxx xxxxxxx/xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx, xxxxx xxxxxxxxx $name')
			.then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
