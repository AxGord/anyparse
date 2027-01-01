class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxx xx xxxxxxx xxxxxxx, xxxxxxx xx, xx\nxxxxx\nxxxxxxx/xxx xxxxxxx, xxxxxxxxxxxxxx, xxxxxxx\n'
		+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxxxxxxxx xx xxxxx\n'
		+ 'xx/xxxxxxx xxxxxxxxxxxxxx xxxxx/xxxxx, '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
