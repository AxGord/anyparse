class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h('xxxxxxxxx xxxxx xxxxxxxxx xxxxx xx xxxxxxxxx/xxxxx/xxx/xxxxx xxxxxxxxx xxx xx\nxxxxxxx xxx xxxxx/xxxxxxxxxxxxxx $name')
			.then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
