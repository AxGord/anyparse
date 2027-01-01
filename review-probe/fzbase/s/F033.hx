class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h(
			'${name}xxxxxxxxxxxxxx xxx, xxxxx/xx\nxxxxxxx xxxxxxxxxxxxxx\n'
			+ 'xxx xx xxxxxxxxx xxxxxxxxx xxxxx/xx xxxxxxxxxxxxxx xxxxx xxxxxxxxx, xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xxxxxxx xxxxxxxxx '
			+ 'xxxxxxx, xxx xxxxx xxxxxxxxx/xxxxx xx xxxxxxxxx xxxxxxxxx/xxxxxxxxx xxxxxxxxx\nxxxxxxx xxxxxxxxx\n'
		).then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
