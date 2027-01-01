class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxx/xxx ${foo(a, b)}\nxxxxxxxxx $name $c $name xxxxx xxxxxxxxx $name/xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx $name/$name'
			+ ' xxxxxxxxx xxx\n',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
