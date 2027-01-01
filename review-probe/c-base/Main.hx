@:nullSafety(Strict)
class Main {

	static function f(x:Int):Null<Int> {
		return x > 90 ? null : x;
	}

	static function g(xs:Array<Int>):Null<Array<Int>> {
		final out:Array<Int> = [];
		for (x in xs) {
			if (x == 2) continue;
			final w:Null<Int> = f(x);
			if (w == null) return null;
			out.push(w);
		}
		Sys.println(out.length);
		return out;
	}

	static function shape(xs:Array<Int>):Null<Array<{n:Int, v:Int}>> {
		final out:Array<{n:Int, v:Int}> = [];
		for (x in xs) {
			if (x == 2) continue;
			final w:Null<Int> = f(x);
			if (w == null) return null;
			out.push({n: x, v: w});
		}
		Sys.println(out.length);
		return out;
	}

	static function main() {
		Sys.println(Std.string([g([1, 2]), g([1, 99]), g([2])]));
		Sys.println(Std.string([shape([1, 2]), shape([1, 99])]));
	}

}
