class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'${name}xxxxxxx xxx xxxxxxx\nxxxxxxxxxxxxxx\nxxxxx xxxxx xxxxx xxxxx xxxxxxxxx xx/xxx xxx xxxxxxx xxxxxxx/xxxxxxxxxxxxxx\n'
			+ 'xxxxxxxxxxxxxx xxx, xxx/xxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxx/xxxxxxx, ',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
