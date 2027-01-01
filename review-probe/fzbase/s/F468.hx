class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => 'xxxxxxxxx xxxxxxxxx\nxxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx $name/${foo(a, b)} $name/$c xxxxxxxxx xxxxxxx $c\n$name'
				+ ', xx, xxx ${foo(a, b)} xxx $name xxxxxxxxx xx xxxxxxxxxxxxxx xxxxxxxxx $name/xxxxxxx xxx\nxx, $name/xxx\nxxxxxxx\n'
				+ 'xxxxxxx xxxxx\nxxxxxxxxx '
		];
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
