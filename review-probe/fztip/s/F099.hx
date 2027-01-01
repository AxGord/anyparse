class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxxxxxxxxx xxxxx xxxxxxxxxxxxxx/xxxxxxx, xx $name xxxxx xx xxxxxxxxxxxxxx xxx xxxxxxx/xxxxx xxxxxxxxx\n'
				+ 'xx xxxxx xxxxx xxxxxxx '
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
