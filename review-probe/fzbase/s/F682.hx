class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxxxxxxxxxxxxx xxxxxxxxxxxxxx xx xxxxxxxxxxxxxx xxxxxxxxx/xx xxxxxxxxx xxx xxxxx xxx xxxxx/xx xxxxxxxxx xxxxxxxxx '
				+ 'xxxxx/xxxxxxxxxxxxxx, xxx, xxx xxxxxxxxxxxxxx xxx, xxxxxxxxxxxxxx xxx, xxxxxxxxx xxxxx xxxxx xxx xxx xxxxxxx xxxxxxxxx '
				+ 'xxxxxxx/xxxxx xx, xxxxx xxxxxxxxx '
				+ bar('a', 'b')
			)
		else
			out.add('b'); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
