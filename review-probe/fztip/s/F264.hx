class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'$c ${foo(a, b)}, $name/xxx xxxxxxxxx xxxxxxx\nxx $name xxxxxxx\nxxxxxxx $c/xx $name xx xxxxx/xxxxxxxxx\n$name $name'
				+ '/xxxxxxxxxxxxxx, $name/xx xxxxxxx xxx ${foo(a, b)} ${foo(a, b)} $c, $name, $c/$name\nxxxxx xxxxx xxxxxxx, xx\n$name\n'
				+ '${foo(a, b)} '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
