class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xx\n$name\n$c\nxx/xxxxxxx\nxxx xxxxxxxxx\nxx $name ${foo(a, b)}/xxx\nxxx xxxxxxxxx/${foo(a, b)}'
				+ ' xxxxx/xxxxx, xxxxxxx xxxxxxxxx, ${foo(a, b)} $name xxxxxxxxxxxxxx xxxxxxx xxxxx '
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
