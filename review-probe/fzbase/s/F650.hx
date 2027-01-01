class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxxxxxx xxxxxxxxx/xxxxxxxxxxxxxx/xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xxx, xxxxxxx\n'
				+ 'xxx xxxxxxxxx xxxxx xxxxx, xxxxx, xx, xxxxxxxxx xxxxx xxxxxxxxxxxxxx/xx xxxxxxxxxxxxxx/xxxxxxxxx xxx xxxxxxx/xxxxx\n'
				+ 'xx xxxxxxxxxxxxxx xxxxx xxxxxxx xxxxx, xxxxxxx/xx/xxxxxxxxx xx xxxxxxxxxxxxxx\n'
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
