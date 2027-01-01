class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxx, $name, ${foo(a, b)} xxxxxxxxxxxxxx xxxxx xxxxx xxxxxxx\nxxxxxxxxx xx, xxxxxxxxxxxxxx xxxxx xxxxxxx xx/xxxxxxxxxxxxxx '
				+ '${foo(a, b)} xxx xx/xxxxx xxxxxxx xxxxxxxxx/xxxxxxx/xxxxxxxxxxxxxx/xxxxxxxxxxxxxx/xxxxxxx, xxxxxxx, xxx, xxxxxxxxx, '
				+ 'xxxxxxxxx xxxxxxxxx '
				+ bar('a', 'b')
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
