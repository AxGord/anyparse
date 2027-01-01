class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'xxxxx xxxxx xx xxxxx xxxxxxxxx $name/$c\nxxx xxxxxxx xx/$c xxxxxxxxx xxxxxxx xxx\nxxxxx $c/xxxxxxxxx/xxxxxxxxx\nxx xxx, xx '
			+ '$c, xxxxxxxxxxxxxx xxxxxxxxx xx xxx xxxxxxxxxxxxxx, xx, '
		).then(() -> done(name), e -> fail(e, name)); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
