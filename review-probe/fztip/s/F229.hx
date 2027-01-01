class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(x -> {
					a1();
					b1();
				}, name, 'xxxxx, xx xxx\nxxxxxxxxx/xxxxx xxx xxxxxxxxx/xxxxxxx xx $c xxx xxx, xxxxxxxxxxxxxx $name\nxxxxx $name'
				+ '/xxxxxxxxxxxxxx '); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
