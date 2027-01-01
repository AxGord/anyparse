class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xx xxxxxxx xxx xxxxxxxxxxxxxx xxx xxx xxxxx/xxxxxxx xxxxxxxxx/xxx/xxx xx/xxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx '
				+ 'xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xxxxx\nxxxxxxxxx, xxxxx xxxxxxxxxxxxxx\nxxxxxxx, '
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
