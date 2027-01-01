class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xxxxxxxxx xxxxxxxxx, xx xxxxxxx xxxxx\nxxxxx, xxx, xxx xxxxxxxxx, xxx/xxxxxxxxx xx\n'
			+ 'xx, xxxxxxx, xxxxxxx xx/xxxxxxxxx xxxxx xxxxxxxxx xxxxxxxxxxxxxx\nxxx xx xxx xxxxxxxxx xxx/xxx/xxxxxxxxx/xxxxx\nxx\n'
			+ 'xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx\nxxxxxxxxx xxxxxxxxxxxxxx xxxxx xx\nxxxxx xxxxxxxxxxxxxx xxxxx xxxxx/xxxxxxx xxxxx '
			+ 'xxx/xxxxxxxxx xxx xx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xx xxxxxxxxx xx xxx, xx/xxxxxxxxx, '
		).then(() -> done(name), e -> fail(e, name)); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
