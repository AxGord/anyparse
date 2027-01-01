class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g('xxxxxxxxxxxxxx\n${name}\n${name} xxxxx\nxx\nxx xxxxx xxxxxxx xx\nxxxxxxxxx xx xxxxxxx/xxxxx\nxxxxxxxxx xxxxx ${name} ' + name, name, a); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
