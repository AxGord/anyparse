class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxxxxxxxxx xxx, xx xxxxxxx/xxxxx xxxxxxxxxxxxxx xxx xxxxxxxxx/xx xxxxxxxxx, xxxxxxxxxxxxxx, xxxxxxx, xxxxxxxxxxxxxx '
			+ 'xxxxxxx xx, xxx, xxxxxxx xxx xxx, xxx xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxx xxxxxxx/xx xxxxxxx\nxxxxx xxx/xxxxx/xxx\n'
			+ 'xxxxxxxxx xxx xxxxxxx, xxx, xxxxxxxxxxxxxx, xx\nxxxxxxx, xxxxxxxxxxxxxx/xxx xx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx\n'
			+ 'xx xxxxxxxxxxxxxx xxxxx xx xxx/xxxxxxxxxxxxxx, xxxxxxxxx ',
			name, a
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
