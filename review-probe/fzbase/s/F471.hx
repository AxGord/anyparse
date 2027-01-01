class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxx xxx xxxxx, xxxxxxxxx/xxxxxxxxxxxxxx xxx, $name xxxxxxxxx xxxxxxxxxxxxxx/xxxxxxxxx\nxxxxxxx/xxx xxx xx\n$c'
				+ '/xxxxx xxxxxxxxx $c xxxxxxxxxxxxxx, $name'
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
