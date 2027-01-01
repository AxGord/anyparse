class Main {
	static function a(xs:Array<Int>):Array<Int> {
		final out:Array<Int> = [];
		for (x in xs) {
			if (x > 5) ;
			out.push(x);
		}
		return out;
	}

	static function b(xs:Array<Int>):Array<Int> {
		final out:Array<Int> = [];
		for (x in xs) {
			if (x > 5) #if js return []; #else throw 1; #end
			out.push(x);
		}
		return out;
	}

	static function main()
		trace(a([1]), b([1]));
}
