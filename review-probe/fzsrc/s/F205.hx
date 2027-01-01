class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = '${foo(a, b)} xxxxxxxxx/xxxxx xxx/xxxxxxxxxxxxxx xxxxxxxxx\n$c\n' + name;
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
