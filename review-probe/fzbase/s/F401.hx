class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxx/xxxxxxxxx xxxxxxxxxxxxxx xx xxxxxxxxx/xxxxxxxxxxxxxx/xxxxxxx, xxxxx xxx xxx xxx\nxxxxx/xxx\nxx xx xx xxxxx\n'
			+ bar('a', 'b'),
			name, a
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
