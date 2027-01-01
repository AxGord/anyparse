class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'$name xxx xxxxxxxxxxxxxx\n$name\nxxx xxxxxxxxx\nxxx $c $name\nxxxxxxxxxxxxxx\n${foo(a, b)}\nxxxxxxxxx $name xxxxx, xx xx\n'
			+ 'xxx/$c/${foo(a, b)}/xxxxx xxx/xxx $name, xxxxxxx xxxxxxxxx $name, ${foo(a, b)}/xxxxx $name $c xxx xxxxxxx/xx xxx '
			+ '${foo(a, b)} xxxxxxx\nxxxxxxxxxxxxxx, $name ${foo(a, b)} $c xx/xx\nxxxxxxxxxxxxxx xxxxxxx xxxxxxx $c $name\nxxxxxxxxxxxxxx\n'
			+ '$c xxxxx, xx, $c $name '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
