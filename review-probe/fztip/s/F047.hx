class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h('xxxxxxxxx xxxxxxxxx xx xxxxxxxxxxxxxx/xxxxxxx, xxxxxxxxxxxxxx xxx/xxxxxxx/xxxxx $c xxxxx xxxxxxxxxxxxxx, $c/xxxxxxx\n')
			.then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
