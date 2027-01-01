class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'$name\nxxxxx xxxxx/xxxxxxx xx/xx xxxxxxx, xxxxxxxxx xxxxxxxxxxxxxx xxxxxxx, xxxxxxxxxxxxxx xxx xxxxx xxxxxxxxxxxxxx '
				+ 'xxxxxxxxx xxxxx, xxxxxxxxx xxx ${foo(a, b)}, xxxxxxxxx, xxxxxxxxx/$name xxx $name/${foo(a, b)}'
				+ ' xxxxxxxxx xxx, xx xxxxxxxxx xxxxxxxxxxxxxx '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
