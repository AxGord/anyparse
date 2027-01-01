class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				items.push({
					name: name,
					doc: 'xxxxx xx\nxxxxxxxxx xxxxxxx xxxxxxx\n$c/xxxxx ${foo(a, b)}\n'
					+ 'xx xxxxxxxxx/xxx/xxxxx xxxxxxxxxxxxxx xxxxx xx xxx/xx\nxxx xx, xxxxxxxxxxxxxx\n$name, xxxxxxx/xxx\n'
					+ 'xxxxxxxxx, xxxxxxxxx/xx xxxxx\n$c xxxxxxxxx, xxxxxxx\n${foo(a, b)}, xx/xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx $name',
					type: macro : Int
				});
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
