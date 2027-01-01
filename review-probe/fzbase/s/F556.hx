class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xx\nxxxxxxxxx\nxxx xx xxxxxxx xxxxxxxxx, xx xxx, xxxxxxxxxxxxxx, xxxxxxx/xx/xxxxxxxxxxxxxx/xx xxxxxxx xxxxxxx '
			+ 'xxxxxxxxxxxxxx xx, xx\nxxxxxxxxx xx/xxxxxxxxx, xxxxx xxx\nxx, xxx, xxxxxxxxx/'
			+ bar('a', 'b')
			+ 'xx/xx/$name xxxxxxxxx xxxxx/xxxxxxxxxxxxxx/xxx xxx/xxxxxxx xx xxx, xx xxxxx/xx ${foo(a, b)} '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
