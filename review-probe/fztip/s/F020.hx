class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xx/xxxxxxxxxxxxxx $name ${foo(a, b)} $name/xxxxxxxxxxxxxx xxxxxxxxxxxxxx\n${foo(a, b)} $name/xxx $c ${foo(a, b)} '
			+ '${foo(a, b)} $name/$c xxxxxxxxx, xxxxx, xxxxxxx xx xx, xxxxxxxxxxxxxx/xxxxxxxxx/${foo(a, b)} $name ${foo(a, b)}/xx xxxxxxx\n'
			+ 'xxx xxxxxxxxx xxx xxxxxxxxxxxxxx xx\nxxxxxxx/xxxxxxxxx/$name $c xxxxxxxxxxxxxx xxxxxxxxxxxxxx $c ${foo(a, b)}, xxxxxxx\n'
			+ '${foo(a, b)} $name, xxxxxxxxx\n$name'
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
