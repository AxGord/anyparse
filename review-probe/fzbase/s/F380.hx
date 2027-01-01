class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxxxxxx/xxxxxxx xxxxxxxxx ${foo(a, b)}, xxx, xxx ${foo(a, b)} $name/xxxxx, xxxxxxxxx xx xxxxx $name xxx/xxxxxxx $name'
			+ ', xxxxxxx\nxx xxx/xxxxxxx xx xxxxx/xx xxxxxxx xxxxxxxxxxxxxx/$name $name\nxxxxxxx ${foo(a, b)} $name ${foo(a, b)}, $name'
			+ '/xxxxxxxxx/xxxxx $name xxx xxxxxxx $c ${foo(a, b)} ${foo(a, b)} ${foo(a, b)} xxx $name xxxxxxx ${foo(a, b)}'
			+ '/xxx xxxxxxx, xxxxxxxxx/xxxxxxxxx/xxxxxxxxxxxxxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
