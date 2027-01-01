class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({ name: name, doc: 'xxxxxxxxx, ${foo(a, b)}\n${foo(a, b)} xxxxxxx ${name} ${name}/', type: macro : Int });
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
