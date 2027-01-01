class G {

	private static function a(): Field {
		final fields: Array<Field> = [
			x(),
			predField('elseIsCall', [
				valueArg('condition', HX_EXPR),
				valueArg('thenBranch', HX_EXPR),
				valueArg('elseBranch', HX_EXPR),
				valueArg('b', HX_EXPR)
			], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), 'True iff a ternary\'s else '
			+ 'branch is a call or a '
			+ 'construction, whose own flat '
			+ 'form is too long for the '
			+ 'line, so the head rides the line '
			+ 'the call opens here; any other '
			+ 'shape keeps the ladder (the `?` and '
			+ 'the `:` each open a line) a'),
			y()
		];
	}

}
