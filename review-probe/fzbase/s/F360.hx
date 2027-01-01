class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, '${foo(a, b)} $name, xxx, xx xxxxx xxxxxxxxxxxxxx, xxxxxxxxxxxxxx\nxxxxxxxxx, xx xxxxx/$name xxx\nxx, xxxxxxxxx\n'
		+ 'xx, xxxxxxxxx $name xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx\nxxxxxxx $name/xxxxxxx xxxxx\nxxxxxxx $c xxxxxxxxxxxxxx\nxx\nxxx $name'
		+ ' xxx $name\nxx '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
