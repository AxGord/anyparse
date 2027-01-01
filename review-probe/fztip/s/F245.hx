class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => 'xxx\nxxxxx xxxxxxx $c, xxxxxxxxx xxxxxxxxxxxxxx xxxxx ${foo(a, b)}, ${foo(a, b)} xxxxxxx ${foo(a, b)}, ${foo(a, b)}'
				+ ' xxxxx xxxxxxx xxxxx ${foo(a, b)}/xx $c\n$name $name xxxxxxx, xxx\nxxxxxxx $name, xx xxxxxxx xxxxx/xxxxx $c xx/xxx '
				+ '${foo(a, b)} xxxxxxxxxxxxxx, '
		];
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
