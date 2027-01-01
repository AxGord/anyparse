class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => 'xx xxxxxxxxx/xx xxxxx xxxxxxx xxxxxxxxx\nxx $name $name, xxxxxxx\n$name\n$c/${foo(a, b)} xxxxx\n$c/$c xxxxxxx\n'
				+ 'xxxxxxxxx, xx xxxxxxx xxx xxx xxxxx/$name xxxxxxx $c xxxxxxx '
		];
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
