class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xx xx xxxxx xx xxxxx xxxxxxxxx xx\nxxxxxxxxx/xx\nxxxxx\nxxxxxxxxxxxxxx\n'
				+ 'xxxxxxxxx xxx xxxxxxxxx xxx xxxxxxx, xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxxxxxx/'
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
