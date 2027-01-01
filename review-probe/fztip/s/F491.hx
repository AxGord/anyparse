class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xx xxxxx xxx xxxxxxxxx/xxxxxxxxx xxxxxxx/xxxxxxx xx\n'
			+ 'xxxxxxxxx xx xxxxxxx, xxxxxxxxxxxxxx xxx/xxxxxxxxxxxxxx, xxxxxxx/xxxxxxxxxxxxxx $name'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
