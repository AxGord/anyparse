class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => '${name}xxx\nxxxxxxx/$c/${foo(a, b)} xxx ${foo(a, b)}/xxxxx\nxxxxxxxxx $c $c\nxxxxx xxxxxxxxxxxxxx xxxxxxxxx/xxx\n'
				+ 'xxxxxxxxx ${foo(a, b)} '
		];
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
