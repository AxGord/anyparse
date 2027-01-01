class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'${name}xxx xxxxxxxxx xxxxxxxxxxxxxx xx xxx/xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx/xxxxx xxxxxxxxx xxxxxxx xxxxx xx xxxxx\n'
			+ 'xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xxxxx xxxxx xxxxxxx xxxxx xxxxxxx xxxxxxx xxxxxxx, xxx/xxxxxxxxx xxxxx\n'
			+ 'xxx xxx xx xxx xxx xxxxxxxxx, xxx\nxxxxxxxxx\nxx xxxxxxxxxxxxxx/xxxxxxx xxxxxxx\n'
			+ 'xxx xxxxxxx xxxxxxxxx xxxxxxxxx xxxxx, xxx, xxxxxxxxxxxxxx xxxxxxxxx xx/xxxxxxx xx xxxxx\nxxxxxxxxxxxxxx xxx, '
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
