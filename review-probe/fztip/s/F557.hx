class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(x -> {
					a1();
					b1();
				}, name, 'xxxxx xxxxx/xxxxxxxxx xxxxx ${foo(a, b)} $name $name ${foo(a, b)} $name $c xx/xx\nxxxxxxxxx\nxxx/$name\n$name'
				+ ' xxxxx, ${foo(a, b)} $name\n$name\nxxxxxxxxxxxxxx\n$name\nxxx, xxxxx\nxxx/xxx xx xxx\n$c\nxx/${foo(a, b)} '
				+ '${foo(a, b)}/xxxxxxxxx xxxxxxx ');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
