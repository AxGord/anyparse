class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xx xxxxxxx xx\nxx xxx/xxxxxxxxx xxxxxxx xxxxx xxxxx\nxxx xxxxxxxxx xxxxx xxxxxxx xxxxxxxxx\nxxxxxxxxx/xxxxx\n'
		+ 'xxxxxxxxx/xx xxxxxxxxxxxxxx\nxx ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
