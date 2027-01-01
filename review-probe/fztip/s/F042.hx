class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxx xxx, $name xxxxxxxxx xx ${foo(a, b)}\nxxxxxxxxxxxxxx xxx $c\n$name xxxxxxxxxxxxxx/$c xx xxxxx/xxxxxxxxx ${foo(a, b)}'
			+ ' xx xxxxx xxxxxxxxxxxxxx\nxxx $name $name/xxxxx/$c xxxxxxxxx/xxxxxxxxxxxxxx, xxx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx\n'
			+ 'xxxxx xxxxx ${foo(a, b)}, xxxxxxxxxxxxxx/xxxxx xxx xx xx xxx, xxxxx, $c xxxxxxxxxxxxxx/xxx, $name'
			+ '/xxxxxxx/xxxxxxxxxxxxxx xxxxxxx ${foo(a, b)}/xx\nxx/'
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
