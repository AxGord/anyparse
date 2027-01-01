class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xx xxxxxxxxx xx/xx xxxxxxxxx, xxxxxxxxxxxxxx xxxxx/xx, xxx, xxx xxxxxxxxx/xxxxxxx xxxxxxxxx xxx/xx xxx\nxxxxxxxxxxxxxx xx\n'
			+ 'xxxxxxxxx/xxxxx xxxxxxxxxxxxxx xxxxxxxxx xx\nxxx, xxx, xx '
		).then(() -> done(name), e -> fail(e, name)); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
