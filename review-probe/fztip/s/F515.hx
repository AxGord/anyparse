class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => 'xx xxxxxxxxx xxx xxx\nxxx\n$name xxxxxxx xx ${foo(a, b)} $name\n$name $name xxxxxxxxxxxxxx/$c/$c, xxxxxxxxx/$name xx '
				+ '$name xxxxxxxxxxxxxx $name, xx xxxxxxxxxxxxxx xx, xx, xxxxxxxxxxxxxx, $c\nxxxxxxxxxxxxxx ${foo(a, b)}, xxxxxxxxx/$name'
				+ ' xx $c $name, xxx xxxxxxxxx\nxxx\nxxxxxxxxx xxxxxxx\nxxx/xxxxxxx\nxxxxx\n${foo(a, b)}, xxxxxxxxx, $name'
				+ ' xxxxxxxxxxxxxx xxxxxxxxxxxxxx $name, $name '
		];
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
