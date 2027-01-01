class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxx/xx $c, xxxxxxxxx xxx ${foo(a, b)} xxx $name ${foo(a, b)}, $c\nxxxxx xxxxxxxxxxxxxx/xx xxxxx/xxxxx xxxxxxx xxxxxxx/'
				+ '$name/${foo(a, b)} xxx xxxxxxxxxxxxxx xxxxxxxxx xxxxx/xx\nxx $name xxxxxxxxx/xxxxx, $name xxxxxxx, ${foo(a, b)} xx $c'
				+ ', xxxxxxxxxxxxxx '
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
