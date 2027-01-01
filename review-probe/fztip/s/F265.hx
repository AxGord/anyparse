class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'$name, xxx\nxx/xxxxxxxxx\n$name\nxxxxxxxxx xx $name\nxxxxx $name xxxxxxxxx ${foo(a, b)} $name xxx xx $name/$name'
				+ ', xxxxxxxxxxxxxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
