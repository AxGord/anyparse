class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxx\nxxxxxxxxx\n$name xxxxx xxxxxxxxxxxxxx ${foo(a, b)}\n$name'
			+ ', xxxxxxx xxxxxxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxx, $name xxxxxxxxx/xxxxxxxxx\nxxxxxxxxx\nxxxxxxx $c'
			+ ' xxxxxxx/xxxxxxxxx/xxxxx $name, xxxxxxx xxxxx $c xxxxxxx xx $name/xxxxx $name/xxxxxxxxx '
			+ bar('a', 'b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
