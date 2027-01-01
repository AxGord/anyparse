class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'$c xxxxxxx xx $name\nxxx, xxxxx\nxxxxxxx xxxxx $name\nxxxxxxxxxxxxxx $name/xxxxxxxxx xxxxx xxxxxxxxx, $name'
			+ ' xxxxxxxxxxxxxx xxxxx/$name/xxxxxxxxx, xxxxx $c\nxxxxxxxxxxxxxx/',
			name, a
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
