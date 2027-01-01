class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxx\nxxxxx/xxxxx xxxxxxx\nxxxxx xxx xxxxxxxxx xxx, xxxxx xxx/xxxxxxxxx/xxxxxxxxx, xxxxxxxxx xxxxx\n'
			+ 'xxxxxxxxx xxx, xx, xxxxxxx xx, xx xx\nxxxxx\nxx xxxxxxxxx xxxxxxx xxxxxxx\n'
			+ 'xxx xxxxx xxxxxxx xx xxxxxxx xxxxxxx xx xxx xx, xxxxxxxxx xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx xx\nxxxxxxxxx '
			+ 'xxxxxxxxxxxxxx xxxxxxxxx xx xxxxxxxxx\nxx xxxxxxx/xxxxxxx xxxxx xxxxxxxxx xxxxxxxxxxxxxx xx xx xx xxxxxxxxxxxxxx xxxxxxxxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
