class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxxxxxxxxxxx/xxxxxxxxx $name ${foo(a, b)} xxxxxxxxx xx, $name $name $name/$name\n$c xxxxxxxxxxxxxx '
			+ '${foo(a, b)}\nxxxxxxxxxxxxxx '
			+ bar('a', 'b')
			+ '${foo(a, b)} xxxxxxxxx, xxxxxxxxx xxxxxxxxx xx xxxxxxx xxx xx ${foo(a, b)} xxxxxxx xx\nxx/';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
