class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xx xxxxxxxxx, xxxxxxxxx xxxxxxx\nxxxxx xxx xxxxx xxx/xx, xxx xxx xxxxx\n'
			+ 'xxxxxxxxx xx xxxxx xxxxxxxxx xxx xxxxxxxxx/xxxxx xx\nxxxxxxxxx xxxxxxx\nxxxxxxxxx/xxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxx '
			+ 'xxxxxxxxx xxxxxxxxx\nxx/xxxxxxxxxxxxxx, xxxxxxx xx/xx xxxxxxx xx xxx, xxxxxxx xxxxxxxxxxxxxx '
			+ 'xx/xx/xxxxx/xxxxxxx/xxxxxxxxxxxxxx xxxxxxxxx xxxxx, xxxxx, xxxxxxxxxxxxxx xxxxxxx\nxxxxxxxxx xxxxxxxxxxxxxx xx/'
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
