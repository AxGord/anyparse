class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = '${name}/xxxxxxxxx ${name} xxxxxxxxxxxxxx xxxxxxxxx, xxxxxxx/xxxxx xxxxx xxx xx, ${name}\n${name}\nxxxxxxxxx/${name}/${foo(a, b)}\n${name} xxxxxxx\nxxx ${foo(a, b)} xx/xx xx xxxxx/${name}\n';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
