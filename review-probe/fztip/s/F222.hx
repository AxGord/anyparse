class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxx $c, xxx xxxxxxx xxx\n$name $name, $name xxxxxxxxx\n${foo(a, b)}\n$name/${foo(a, b)} $name'
				+ ', xxxxxxxxx, xxxxxxxxxxxxxx '
				+ bar('a', 'b')
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
