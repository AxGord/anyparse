class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxxxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx xxxxxxx $name xxxxxxx, xxxxx $name, xxxxxxx xxxxxxxxx\n${foo(a, b)} $c\nxxxxxxxxx, $c '
			+ '$name/$name\n$name $name, ${foo(a, b)}\n$name xx xxxxxxxxxxxxxx, xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx, $c\n$name xxx $name\n'
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
