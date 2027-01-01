class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => '${name}/xx, ${name} ${foo(a, b)} xxxxxxxxx xxx\nxxxxxxx xxxxxxxxxxxxxx ${name} xxxxxxxxx xxxxxxx xxxxxxxxxxxxxx '
				+ bar('a', 'b')
		];
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
