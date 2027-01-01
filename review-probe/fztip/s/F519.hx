class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xxxxx/xxxxxxx, xxxxxxxxxxxxxx, xxxxxxxxxxxxxx, xx/xxxxx xx xxxxxxx xx\n'
			+ 'xx xxxxx, xxxxxxx xxx xxxxxxxxxxxxxx/xxxxx xxx, xxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxx xxxxxxxxx, xxx, xx xx xxxxxxxxxxxxxx '
		).then(() -> done(name), e -> fail(e, name)); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
