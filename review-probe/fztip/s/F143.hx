class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'$c $name $name xx, xxxxx/xx, $name xxxxxxxxx xx xxxxx xxxxxxxxx ${foo(a, b)} ${foo(a, b)}, $c, $c/xx xxxxxxxxx/${foo(a, b)}'
			+ ' xxxxxxx xxx xx, $name $c\n$name $name xxxxxxxxx/$name'
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
