class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xx xxxxx\nxxxxxxxxxxxxxx/xxxxxxxxxxxxxx, xxxxxxxxxxxxxx, xxxxxxxxx/xxxxxxxxx xxxxxxxxx xx xxxxxxxxxxxxxx xxxxx xxx\n'
		+ 'xx xxx xxxxx\n'
		+ 'xxxxxxxxx xx xx xxx xxxxxxxxxxxxxx xx xxxxxxxxxxxxxx '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
