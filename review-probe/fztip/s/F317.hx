class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xxx xxxxxxxxxxxxxx, $name\nxxxxx, xxxxx xxxxx/xxxxx/xx\nxxxxxxx, xxxxxxxxx xx xxxxxxxxxxxxxx xxxxxxxxx\n'
					+ 'xxx xxxxx, ${foo(a, b)}\n'; // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
