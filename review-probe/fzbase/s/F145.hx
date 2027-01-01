class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxx xxxxxxx xxxxxxx, xxxxxxxxxxxxxx/xxx xxxxx xx xxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxx xxxxxxx, xx, '
				+ 'xxxxxxxxx xx xxxxxxx\nxxxxxxx xxxxxxxxx xxx xx, xxxxxxxxx '
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
