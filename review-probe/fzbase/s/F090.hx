class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxx xxx xxxxxxx/$name/$name xxxxxxxxxxxxxx, $name ${foo(a, b)}/xxxxxxxxxxxxxx\nxxxxxxxxx xxxxx xx\n$name $name, xx xx '
			+ '${foo(a, b)} ${foo(a, b)}/$name $name $c ${foo(a, b)} xxxxxxxxxxxxxx $name xx xxxxxxx\nxx ${foo(a, b)} $c xxxxxxxxx '
			+ '${foo(a, b)} $name',
			name, a
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
