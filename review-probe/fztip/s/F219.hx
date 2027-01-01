class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = '${foo(a, b)} $name $c/${foo(a, b)} xxxxxxxxx $name, ${foo(a, b)} xxxxxxx\n$name xxxxxxxxx xxxxx xxxxxxxxxxxxxx '
			+ '$name, ${foo(a, b)}, '
			+ bar('a', 'b')
			+ 'xxxxxxxxxxxxxx/xxxxxxxxxxxxxx $name xxxxxxxxx/xxxxxxxxxxxxxx\nxxxxxxxxx xxxxxxx xxx xxxxxxx\n';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
