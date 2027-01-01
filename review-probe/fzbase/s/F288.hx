class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				items.push({
					name: name,
					doc: 'xx xxx xxxxx\nxx xx xxx\nxxxxxxx xxx xxxxxxx xxxxxxxxxxxxxx xxxxx xxxxx xxxxx xxxxxxx xxxxxxxxxxxxxx\nxxxxxxxxx '
					+ name,
					type: macro : Int
				}); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
