class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: 'xxxxxxx $c xxxxxxxxxxxxxx xxx\nxxxxxxxxxxxxxx/${name} $c, xxxxxxxxx xx\nxxxxxxxxx xx ${foo(a, b)} ${name} ${foo(a, b)} ',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
