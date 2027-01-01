class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxx xxxxxxxxx\nxx xxxxxxxxx, xx, xxx xx, xx/xx xxxxxxxxx, xxxxxxxxxxxxxx xxxxxxxxx/xxx\n'
				+ 'xxxxx, xxx/xxxxxxx xxxxx xxxxxxx xxxxx/xxx\nxxxxx xxx xx xxx\nxxx\nxxxxxxxxx xxx xxxxxxxxxxxxxx xxxxxxxxx xx xxxxxxxxx '
				+ 'xx xxx xxxxx xxx xxxxxxx/xxxxx xxxxxxxxx, xxxxx xxxxxxxxxxxxxx xx xxxxxxxxxxxxxx xx, xx xxxxxxx xxxxxxxxx xxxxx, '
				+ 'xxxxxxxxx\nxx xxx xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx xx xx\nxxx, xxxxxxx xxxxxxxxxxxxxx '
			: 'other'; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
