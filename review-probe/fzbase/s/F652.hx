class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xx xxxxx xxxxxxxxx xxx xxxxxxx xxxxxxxxxxxxxx\n${name} xxxxxxxxxxxxxx '
			+ bar('a', 'b')
			+ 'xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxx xxxxx\nxxx xxx\n${name} xxxxxxx xxxxxxxxx\n${name}/xxxxx '
		).then(() -> done(name), e -> fail(e, name)); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
