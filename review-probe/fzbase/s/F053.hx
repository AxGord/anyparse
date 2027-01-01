class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xx xxxxxxxxxxxxxx xxxxxxx xxx\nxxxxxxx xxxxxxx $name $c, xxxxxxxxx xxx\nxxxxx\n'
				+ 'xxxxx/xxxxxxx, xxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx '
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
