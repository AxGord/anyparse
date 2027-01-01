class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxxxxxxxxxxx, xxxxx, xx\nxxxxx, xx $c/xxxxx\n$c ${name} ${name} '
						+ bar('a', 'b')
						+ '${name}/xxx/${name} ${foo(a, b)} xx ${foo(a, b)} xxx/xxxxxxx xx xxxxxxx\nxxxxxxx xx xxxxx '
				]; // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
