class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'${name}xxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx\n'
			+ 'xxxxxxx xxxxx/xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx, xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx, '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
