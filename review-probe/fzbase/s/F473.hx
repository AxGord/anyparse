class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxx xxxxxxxxxxxxxx xxxxxxx xxxxxxx\n$c, xxx xxxxx xxxxxxx xxxxxxx, xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxx xxxxx xx '
		+ 'xxxxxxx xxxxxxx $name xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xxxxxxx ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
