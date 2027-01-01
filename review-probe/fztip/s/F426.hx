class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, '$name xx xxxxxxxxx, xxxxxxx\nxxxxx\nxxxxxxxxxxxxxx, xxxxxxx xxxxxxxxx xxxxx/xxxxx\n${foo(a, b)}/xx xxxxx\n'
		+ 'xxxxxxxxxxxxxx xxxxxxx xxxxx xx, xxxxxxxxxxxxxx\nxxx xxxxxxxxxxxxxx xxxxxxxxx\nxxxxxxxxxxxxxx, $name'
		+ ' xxxxxxxxxxxxxx/xxxxxxxxx ${foo(a, b)} xxxxx\nxxxxx/'
		+ bar('a', 'b')
		+ 'xx xxxxx ${foo(a, b)} xxxxxxxxx, xxxxxxxxxxxxxx/xxxxx xxxxx\n$c xxxxxxxxx xxx xxxxxxxxx xxxxx ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
