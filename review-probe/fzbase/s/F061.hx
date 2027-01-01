class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = '$name\n$name xx xxxxx ${foo(a, b)} ${foo(a, b)} xx $c xxxxxxxxxxxxxx\nxxxxxxxxx/xxxxx xx xxxxx xxxxx/$c'
			+ '/xxx xxxxxxxxx $name/xxxxxxx\n$c xxxxxxx ${foo(a, b)} xxxxxxxxx xxxxxxx, xxxxxxxxxxxxxx xxx xx\n${foo(a, b)}\n'
			+ '$name xxxxxxxxx\n$name\n${foo(a, b)} '
			+ bar('a', 'b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
