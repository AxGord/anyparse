class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxxxxxx xxxxxxxxxxxxxx/xxx xxxxx/xxxxxxxxx xxxxx/xxxxxxx xx xx xxxxxxx, xxxxxxxxx xxxxx xx/xxx/xxx, xxxxxxxxx xxx/xxx '
			+ 'xx/xxxxxxx xxxxx xxxxxxx, xxxxxxxxx xx xxxxxxx/xxxxxxxxx xxxxxxxxx xxx/xxxxxxx/xxxxx xxxxxxxxxxxxxx\n'
			+ 'xx xxx xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx xxx/xxxxx xxxxx xxx, xxxxxxxxx xxx, xx/xxxxxxxxx, '
			+ 'xxxxxxxxxxxxxx/xxxxx xx, xxxxxxxxxxxxxx xxxxx\nxxxxxxx xx, xx/xxxxxxx, xxx, '
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
