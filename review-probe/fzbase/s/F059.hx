class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xx xx\nxxx xxxxxxxxxxxxxx/xxxxxxxxxxxxxx\nxxx xxx/$name $name xxx/xxxxxxxxx\nxxxxxxx $name $name'
				+ '/xxxxxxxxxxxxxx xxxxxxxxx xxxxx xxxxxxx $name xx, xxxxxxxxx, xxxxxxxxx xxxxxxxxxxxxxx, xxxxxxx xxxxxxxxx\nxxx/xxxxxxx $c'
				+ '\nxxxxxxxxxxxxxx xxxxxxxxx xxxxx\n$name'
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
