class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxx/xxxxxxx xxxxx, xxxxxxx/xx xxxxxxxxx xxxxxxxxx\nxxx\nxxxxxxx\nxxxxx xx xxx\nxxxxx xxxxxxx xxxxxxx\nxxxxxxx '
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
