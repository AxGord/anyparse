class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxx, xx xxxxxxx xx, xxxxxxx/xxxxx/xxxxxxx\nxxxxx xx/$name xx\nxxxxxxxxx $name'
			+ ', xxxxx xxx xxxxxxx, xx xxxxxxxxxxxxxx xxxxx xxxxxxxxx/xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx\n$c ${foo(a, b)}'
			+ ' xxxxxxxxxxxxxx, xxxxx xxxxx xxx xxxxxxxxx $name/xxxxx/xx, xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxxxx\n'
			+ 'xxxxxxx, xx/xxxxxxxxxxxxxx/${foo(a, b)}/xx, xxxxxxx xxxxxxxxx, xxxxxxx xxxxxxx xxxxxxxxx ${foo(a, b)}, $name, '
			+ bar('a', 'b'),
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
