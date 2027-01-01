class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxxxx/xxxxxxxxxxxxxx xx xxxxxxxxx/xxxxxxxxx/xxxxx xxxxxxx\nxxxxxxxxx\n'
			+ 'xxxxx/xxxxxxx xxxxxxxxxxxxxx xxxxx xx xxxxx/xxxxxxxxx xxxxxxxxx, '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
