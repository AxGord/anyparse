class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xx $name xxx\nxxxxxxxxx\nxxxxxxxxxxxxxx $name $c/xx xxxxxxxxx\n$c/xxxxxxxxxxxxxx $name xx xxxxxxxxxxxxxx\n'
			+ 'xx xxx xxxxxxxxx xxx, $c\n$name '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
