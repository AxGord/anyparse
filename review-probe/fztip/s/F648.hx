class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxx xxxxxxx/xxxxxxxxx xx\n'
				+ 'xxxxxxxxxxxxxx, xxxxxxxxx xxxxxxxxxxxxxx/xxxxx/xxx xx xxxxxxxxxxxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxx '
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
