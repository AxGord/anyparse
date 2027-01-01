class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxx xxx, $name\nxxxxxxxxxxxxxx $name/xxxxxxxxx $c\nxxx xxxxxxx xxx xxx xx/xxxxxxxxxxxxxx xxxxx\nxxx\n'
		+ 'xxxxx xxxxxxxxxxxxxx xxxxxxx, xx $name xxx/xxx xxx xxxxxxxxx xxxxxxxxx\nxxxxx xxxxxxx $c $c'
		+ ', xxxxxxx xxxxx xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xxxxxxx xxxxx xxxxxxxxxxxxxx, xx/xx\n'
		+ 'xxxxxxxxxxxxxx, xx xxxxxxxxx xxxxx, xx xxxxxxxxxxxxxx xx/xxxxxxxxx, xxxxx, $name, ${foo(a, b)}\nxxx/xxxxx $name xx '
		+ bar('a', 'b')
		+ 'xxxxxxx/xxxxxxxxx xxx, $name xxxxxxx, $c, xxxxx xxxxxxxxxxxxxx xxx, xxxxx xxxxxxxxx xxx ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
