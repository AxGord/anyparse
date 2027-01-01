class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxx\nxxxxxxxxx\nxxxxxxxxxxxxxx/xx xx xxx xxxxxxxxx\nxxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxx xx xxxxxxxxxxxxxx '
		+ 'xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxx\nxxx\nxxxxxxx\nxxx xxxxxxxxx xxxxxxx\n'); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
