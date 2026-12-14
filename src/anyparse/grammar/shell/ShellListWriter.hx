package anyparse.grammar.shell;

/** The one answer to "how is a parsed shell list written with its original spelling". */
@:nullSafety(Strict) final class ShellListWriter {

	public static function write(list: ShellList): String {
		final output: StringBuf = new StringBuf();
		output.add(list.leading);
		final body: Null<ShellListBody> = list.body;
		if (body != null) {
			andOr(output, body.first);
			for (link in body.rest) {
				output.add(separator(link.separator));
				layout(output, link.after);
				andOr(output, link.next);
			}
			if (body.end != null) output.add(separator(body.end));
		}
		layout(output, list.trailing);
		return output.toString();
	}

	public static function writeWord(word: ShellListWord): String {
		return wordPart(word.first) + word.rest.map(wordPart).join('');
	}

	private static function separator(value: ShellListSeparator): String {
		return switch value {
			case Sequential: ';';
			case Background(token): token;
			case Newline(lineBreak): lineBreak.raw;
		};
	}

	private static function andOr(output: StringBuf, value: ShellAndOr): Void {
		pipeline(output, value.first);
		for (link in value.rest) {
			output.add(link.token);
			layout(output, link.after);
			pipeline(output, link.next);
		}
	}

	private static function pipeline(output: StringBuf, value: ShellPipeline): Void {
		output.add(value.negation.token);
		layout(output, value.negation.after);
		command(output, value.first);
		for (link in value.rest) {
			output.add(link.token);
			layout(output, link.after);
			command(output, link.next);
		}
	}

	private static function command(output: StringBuf, value: ShellSimpleCommand): Void {
		switch value {
			case Prefixed(prefixed):
				prefix(output, prefixed.first);
				for (item in prefixed.prefixes) prefix(output, item);
				if (prefixed.invocation != null) invocation(output, prefixed.invocation);
			case Invoked(call):
				invocation(output, call);
		}
	}

	private static function prefix(output: StringBuf, value: ShellCommandPrefix): Void {
		switch value.item {
			case Assigned(assignment):
				output.add(assignment.binding);
				output.add(assignment.value.map(wordPart).join(''));
			case Redirected(redirect):
				redirection(output, redirect);
			case Heredoc(open):
				heredoc(output, open);
		}
		output.add(value.after);
	}

	private static function invocation(output: StringBuf, value: ShellInvocation): Void {
		output.add(writeWord(value.name.word));
		output.add(value.afterName);
		for (argument in value.arguments) {
			switch argument.item {
				case Word(word):
					output.add(writeWord(word.word));
				case Redirected(redirect):
					redirection(output, redirect);
				case Heredoc(open):
					heredoc(output, open);
			}
			output.add(argument.after);
		}
	}

	private static function redirection(output: StringBuf, value: ShellRedirection): Void {
		output.add('${value.descriptor}${value.token}${value.beforeTarget}${writeWord(value.target.word)}');
	}

	private static function wordPart(value: ShellCommandWordPart): String {
		return switch value {
			case ContinuedLine: '\\\r\n';
			case Part(part): ShellWordWriter.part(part);
		};
	}

	private static function layout(output: StringBuf, value: ShellCommandLayout): Void {
		switch value {
			case WithBreak(layout):
				final lineBreak: ShellLineBreak = layout.lineBreak;
				output.add(layout.horizontal);
				output.add(lineBreak.raw);
				output.add(layout.rest);
			case Inline(raw):
				output.add(raw);
		}
	}

	private static function heredoc(output: StringBuf, value: ShellHeredoc): Void {
		output.add('${value.descriptor}${value.token}${value.beforeTarget}${value.target}');
	}

}
