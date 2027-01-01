class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'$name xxxxxxxxx xxxxxxx $name/xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxxxx $name/xxxxxxx $c $c $c\nxxxxxxxxx $c $name\n$c'
				+ '/xxxxxxxxxxxxxx xxxxxxxxx, '
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
