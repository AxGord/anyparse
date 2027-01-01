class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxx/xxx, xxxxxxxxx/xx/xx xxxxxxxxx xxx xxxxx xxxxxxxxx xxxxxxxxx, xx xxxxxxxxx\n'
		+ 'xxx xxxxx, xxxxx xxxxx, xx xxxxxxx xx, xx xxx xxx, '
		+ 'xxxxxxxxxxxxxx '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
