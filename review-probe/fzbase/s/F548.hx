class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xx xx/xxxxxxx/xxxxx\nxxxxxxx/xxxxxxx/xxxxxxxxx xxxxx, xxxxxxxxxxxxxx\nxxxxxxxxx xxx xxxxx, xxxxx\nxx xxx\n'
		+ 'xx xx xxxxx xxx xxxxxxxxx xxx\nxxxxxxxxx xx\nxxxxxxxxxxxxxx, xx xxxxxxxxxxxxxx xxxxxxxxx, xxx xxxxxxxxx/xxxxxxx xxx '
		+ 'xxxxxxxxx xxx xxxxx xxxxxxx xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xx, xxxxxxxxxxxxxx/xx xxxxx xx xx/xxxxxxxxx '
		+ 'xxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx '); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
