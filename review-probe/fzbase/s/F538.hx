class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xxx xxxxxxx xxxxx xxxxx/xxxxxxxxx, xxxxxxx xxxxxxx xxxxxxx xxxxxxxxx xxx xxxxxxxxx/xxxxxxxxx, xxx, xxxxxxx\n'
			+ 'xxxxxxxxx, xx xxxxx xxxxxxx, xxx\nxxxxx xxx xxxxxxxxx xxx xxxxxxxxxxxxxx/xx xxx\n'
			+ 'xxxxxxxxxxxxxx xxxxxxxxx/xx xx/xxxxxxxxxxxxxx, xxxxxxxxx xxxxxxxxxxxxxx\nxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxx '
			+ 'xxxxxxxxx xxxxxxxxx xx, xxxxxxxxxxxxxx xxxxx xxxxxxx xxxxxxxxx xxx xx, xx, xxx xxxxxxx xxxxxxxxx, '
			+ bar('a', 'b')
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
