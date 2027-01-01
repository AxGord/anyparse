class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxxxx\nxxxxxxx/xx/$name, xxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx/$name xxxxxxx\n'
		+ 'xxxxxxxxxxxxxx xxxxxxx, xxxxxxxxx xxxxxxx/xxxxxxxxx\nxxxxxxxxxxxxxx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxx ${foo(a, b)} $c'
		+ ' xx, xxxxxxxxx/xxxxxxxxx\nxxxxxxx\n$c/xxxxxxxxxxxxxx xxxxx xxxxxxxxx/xx, xxxxxxxxxxxxxx/xxx\nxxxxxxxxx\n${foo(a, b)}'
		+ ' xxxxxxxxx xxxxx, xx\nxxxxxxx\nxxxxxxxxx xxxxxxxxxxxxxx xxxxx xxx xxxxx $name xxxxxxxxx, '
		+ bar('a', 'b'));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
