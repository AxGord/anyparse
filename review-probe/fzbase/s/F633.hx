class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxxxxxxx xxxxxxx xxx $c\nxx $name xxxxxxxxx/$c xxxxxxxxx ${foo(a, b)}/xx $c/$c/xxxxxxx, $c xxxxx\n$c\n$name $name\n'
				+ 'xxxxxxx\nxxxxxxxxxxxxxx xxxxx, $c xx $name xxxxxxxxx, xxxxxxxxxxxxxx $c/$c $name ${foo(a, b)} xxxxx $name\n'
				+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxxxx/xxx\n${foo(a, b)}/xxxxxxxxx xxxxxxxxxxxxxx\n$name/xxxxxxx, $name'
				+ ' xxxxxxxxxxxxxx xx xxxxxxxxxxxxxx\nxx ${foo(a, b)}/xxx/'
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
