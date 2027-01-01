class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxx xx xxxxx, xxxxxxxxx\nxxxxxxxxxxxxxx\nxxxxxxx/xx/xxxxx\n'
		+ 'xxxxxxxxxxxxxx xxxxx/xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xx '
		+ bar('a', 'b')
		+ 'xxxxxxxxx, xxxxxxxxxxxxxx xxx\nxxxxx/xx/xxxxx/xxxxxxxxx/xxxxxxxxxxxxxx $name'
		+ '/xxxxxxxxx xxxxxxxxx '); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
