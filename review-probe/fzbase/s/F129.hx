class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String =
			'xx xxxxxxxxx $name xxxxxxxxxxxxxx/xxxxxxxxx xxx, $name\nxxxxxxxxx, $name xxx\nxx, xxxxxxxxx $name/xx xxxxxxx ${foo(a, b)}'
				+ ' xxxxxxxxx, ';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
