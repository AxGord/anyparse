class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				items.push({ name: name, doc: 'xxxxx, ${name}/xx, xxxxxxxxxxxxxx xx xxxxxxx/${name} ${foo(a, b)} ', type: macro : Int });
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
