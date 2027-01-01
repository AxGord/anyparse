class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxx\n$c/$name\n${foo(a, b)} xx xxxxx/$name xxxxxxxxxxxxxx/xxxxx\nxxxxxxxxx\nxxxxxxx $c/xxxxxxx/xxxxxxxxx xxxxx $name'
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
