class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxxxxxxxxx xx, xxxxxxxxxxxxxx, xx/xxxxxxxxxxxxxx, xx, xx, xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xx xxxxx xxxxxxxxxxxxxx '
			+ 'xxx xxxxxxx xxxxx, xxxxxxx, xxxxxxx\nxx\nxxxxxxxxx xx xxxxxxxxx xxxxx\n'
			+ 'xxx xx/xxxxxxx xxxxx, xxx xxxxxxxxx/xx xx xx xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx ',
			name, a
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
