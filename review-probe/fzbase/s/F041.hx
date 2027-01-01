class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		items.push({
			name: name,
			doc: '${name}xxxxx/${foo(a, b)}/${foo(a, b)}/xxxxxxxxxxxxxx $c/$c xxxxxxxxxxxxxx $c, xxxxx xxxxxxxxxxxxxx xxxxxxx, $c xxxxx '
			+ '$name xxxxxxxxxxxxxx xxxxxxx, xxx, $name xxxxx\nxxxxxxxxxxxxxx $name xx, $name, $c $c/xxxxxxxxxxxxxx/xxxxxxx xxxxx xxx\n'
			+ '${foo(a, b)}\n$name ',
			type: macro : Int
		});
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
