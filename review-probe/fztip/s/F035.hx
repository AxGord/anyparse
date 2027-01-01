class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'${name}xx/xxxxxxxxxxxxxx\nxxxxx xxxxxxxxx xxx xxxxxxxxx, xxxxxxxxxxxxxx, xxx, xxxxxxxxx xxxxxxxxx/xx xxxxxxxxx xxxxxxxxx '
			+ 'xx\nxxxxxxxxx xxx xx xxxxxxxxx xxxxxxx, xx xxxxxxxxx/xxxxxxx xxx xxxxxxxxx/xx/xxxxx xxxxxxx xxxxxxx\n'
			+ 'xxx xxxxxxxxxxxxxx xxx xxxxx xxxxx xx xxxxxxx '
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
