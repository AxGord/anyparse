class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = '$name xxxxxxxxx, xxxxxxxxx xx xxxxxxxxxxxxxx $c xx ${foo(a, b)} $name\nxxx xx, xxxxx xxxxx $c $c xxxxx $c '
			+ '${foo(a, b)} xxxxx $name/xxxxxxx\n$c, $name ${foo(a, b)} xxxxxxxxxxxxxx xxxxxxxxx, xxx, $name ${foo(a, b)}, '
			+ '${foo(a, b)}/xxxxxxxxxxxxxx\n$name $name/${foo(a, b)} xx\n${foo(a, b)} xxxxxxxxx $c\n${foo(a, b)} ${foo(a, b)}'
			+ '\nxxxxxxxxxxxxxx/xxxxx/$name\nxxxxx/xx/xxxxxxxxxxxxxx xxx, xx '
			+ bar('a', 'b'); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
