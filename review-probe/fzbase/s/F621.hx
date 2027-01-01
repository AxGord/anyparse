class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxxxx/xx xxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxx/xxxxxxx\nxxxxxxxxx xx xxx\n'
		+ 'xxxxx xxxxxxx/xxxxx xx/xxxxxxxxx, xxx/xxxxx '
		+ bar('a', 'b')
		+ 'xxxxx, xxxxxxx xxxxxxx xxx\nxxx xxxxxxxxx xxxxxxx $name/xxxxxxxxx $c xxxxx/$c $name xxxxxxxxxxxxxx\n');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
