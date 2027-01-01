class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xxxxxxx/xxxxxxx, xxx\nxxxxxxxxxxxxxx xxxxx xxx xxxxxxxxx\nxxxxxxxxxxxxxx\n'
			+ 'xx xxxxxxxxx xx, xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx\n'
			+ bar('a', 'b')
			+ 'xxxxxxxxx xxxxxxxxx\nxxxxxxxxx xx xxxxx ${foo(a, b)} xxxxxxx, xxxxxxxxxxxxxx/xxxxx/xxxxxxx '
		).then(() -> done(name), e -> fail(e, name)); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
