class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxx $name/xxxxx xxxxxxxxx $name, xxxxxxx ${foo(a, b)} xxxxxxxxx\nxxxxxxx, xxxxxxxxxxxxxx $c $name\nxx xxxxxxx $name'
		+ ', xxxxxxx, xxx\n$name, xxxxxxxxx\nxxxxxxx xx xx xx xxx xx\nxxx xxxxxxx, xxxxxxxxxxxxxx xx xxxxxxx xxxxx xxxxx\n$c\n'
		+ 'xxxxxxxxxxxxxx xx xxxxxxx xxxxxxxxxxxxxx\nxxx\n${foo(a, b)}\nxxxxxxx\nxxxxx $name xxxxxxxxx/xxxxx xx xx ${foo(a, b)}'
		+ ' xxxxxxxxx/xxxxxxxxx xxxxx/$name\nxxx ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
