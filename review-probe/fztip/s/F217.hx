class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xx xxxxxxxxx xxxxxxx ${foo(a, b)}/xxxxxxxxxxxxxx\nxxx xxx/xxxxxxx $name $name\nxxxxxxxxx\n'
			+ 'xxx xxxxxxxxx xxxxx xxxxxxxxxxxxxx\nxxx xxxxxxxxx ',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
