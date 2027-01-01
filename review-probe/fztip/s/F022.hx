class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxx, ${foo(a, b)} $c xxxxxxxxx xxxxxxx ${foo(a, b)} xx/xxx xxxxxxxxxxxxxx xxx xxxxxxx xxxxxxxxx\n$name'
			+ '/xxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx ',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
