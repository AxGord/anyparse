class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxxxxxxxxx/xxxxxxxxx, xxxxxxxxxxxxxx xx\nxxxxx\n'
			+ 'xxxxxxxxxxxxxx xxx, xxxxxxxxx/xxxxxxxxx xx, xxx xxxxxxxxx/xxxxxxx xxxxxxxxxxxxxx/xxxxx xxxxxxxxx\nxxx, xx/$c'
			+ ' xxxxx xxx/xxxxxxxxx xxxxxxx/xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx\nxxx, xxxxxxxxx\nxxxxxxxxx xxxxx $name',
			name, a
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
