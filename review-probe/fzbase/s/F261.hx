class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxx\nxxx xxx xxxxxxxxxxxxxx/xxxxxxxxx\nxxxxx xxxxxxx xxxxx xxxxxxxxxxxxxx/xxxxxxx xxxxx\nxxx, $name'
		+ '/xxxxxxxxx/xxxxxxxxxxxxxx\nxxxxx/xxxxx ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
