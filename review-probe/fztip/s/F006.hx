class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				items.push({
					name: name,
					doc: 'xxx xxxxxxxxxxxxxx\nxxxxxxx xxx $name\nxxxxxxx $name\nxxxxxxxxx\nxxxxxxxxx xx xxxxx $name'
					+ ' xxxxxxxxx xxxxx xx xxxxxxx xxx xx xx xx $name xx, xxx\nxxxxxxxxx xxxxxxxxxxxxxx $c\n',
					type: macro : Int
				});
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
