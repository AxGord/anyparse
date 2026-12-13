package anyparse.query.cli.gate;

/**
 * The evidence retained for one pipeline stage.
 */
typedef HookStage = { final words: Array<String>; final inputs: Array<String>; final nested: Array<String>; };

/**
 * The command name, arguments and classification retained for the hook.
 */
typedef HookCommand = {
	final head: String;
	final args: Array<String>;
	final rtkRead: Bool;
	final vcs: Bool;
	final gitGrep: Bool;
};

private enum HookRedirect {
	Input;
	Output;
	Heredoc;
	HereString;
}

/**
 * The one answer to "how does the read gate read shell statements, pipeline stages, words, input paths and nested commands?"
 * The hook bounds the input and handles nested commands separately.
 */
@:nullSafety(Strict) final class GateShell {

	private static inline final TRIPLE_REDIRECT_WIDTH: Int = 3;

	private final _statements: Array<Array<HookStage>> = [];
	private final _heredocs: Array<String> = [];
	private final _src: String;

	private var _pipeline: Array<HookStage> = [];
	private var _stage: HookStage = { words: [], inputs: [], nested: [] };
	private var _word: String = '';
	private var _open: Bool = false;
	private var _redirect: Null<HookRedirect> = null;
	private var _i: Int = 0;

	public function new(src: String) _src = src;

	public function parse(): Array<Array<HookStage>> {
		while (_i < _src.length) { // noqa: hand-source-scanner
			final ch: String = _src.charAt(_i);
			final next: String = _src.charAt(_i + 1);
			switch ch {
				case ' ', '\t', '\r':
					flushWord();
					_i++;
				case '\n':
					endStatement();
					_i++;
					skipHeredocs();
				case '\\':
					if (next != '\n') append(next);
					_i += 2;
				case "'":
					_open = true;
					_word += quotedBody("'");
				case '"':
					doubleQuotes();
				case '$' if (next == '('):
					_open = true;
					if (_src.charAt(_i + 2) == '(')
						_i = closingParen(_i + 2);
					else
						nestedParen();
				case '`':
					_open = true;
					_stage.nested.push(quotedBody('`'));
				case '#' if (!_open):
					final newline: Int = _src.indexOf('\n', _i);
					_i = newline == -1 ? _src.length : newline;
				case ';', '(', ')':
					endStatement();
					_i++;
				case '&' if (next == '>'):
					flushWord();
					_redirect = Output;
					_i += _src.charAt(_i + 2) == '>' ? TRIPLE_REDIRECT_WIDTH : 2;
				case '&':
					endStatement();
					_i += next == '&' ? 2 : 1;
				case '|' if (next == '|'):
					endStatement();
					_i += 2;
				case '|':
					endStage();
					_i += next == '&' ? 2 : 1;
				case '<', '>':
					redirection(ch, next);
				case _:
					append(ch);
					_i++;
			}
		}
		endStatement();
		return _statements;
	}

	private function append(ch: String): Void {
		_word += ch;
		_open = true;
	}

	private function quotedBody(quote: String): String {
		final end: Int = _src.indexOf(quote, _i + 1);
		final body: String = _src.substring(_i + 1, end == -1 ? _src.length : end);
		_i = end == -1 ? _src.length : end + 1;
		return body;
	}

	private function doubleQuotes(): Void {
		_open = true;
		_i++;
		while (_src.charAt(_i) != '' && _src.charAt(_i) != '"') { // noqa: hand-source-scanner
			final ch: String = _src.charAt(_i);
			final next: String = _src.charAt(_i + 1);
			if (ch == '\\') {
				if (next != '\n') _word += ['"', '\\', '$', '`'].contains(next) ? next : '\\$next';
				_i += 2;
			} else if (ch == '$' && next == '(' && _src.charAt(_i + 2) != '(') {
				nestedParen();
			} else if (ch == '`') {
				_stage.nested.push(quotedBody('`'));
			} else {
				_word += ch;
				_i++;
			}
		}
		_i++;
	}

	private function nestedParen(): Void {
		final from: Int = _i + 2;
		final end: Int = closingParen(from);
		_stage.nested.push(_src.substring(from, Std.int(Math.max(from, end - 1))));
		_i = end;
	}

	private function closingParen(from: Int): Int {
		var depth: Int = 1;
		var cursor: Int = from;
		while (_src.charAt(cursor) != '') { // noqa: hand-source-scanner
			final ch: String = _src.charAt(cursor);
			if (ch == '\\') {
				cursor += 2;
			} else if (ch == "'") {
				final end: Int = _src.indexOf("'", cursor + 1);
				cursor = end == -1 ? _src.length : end + 1;
			} else if (ch == '"') {
				cursor++;
				while (_src.charAt(cursor) != '' && _src.charAt(cursor) != '"') cursor += _src.charAt(cursor) == '\\' ? 2 : 1;
				cursor++;
			} else {
				if (ch == '(') depth++;
				if (ch == ')' && --depth == 0) return cursor + 1;
				cursor++;
			}
		}
		return _src.length;
	}

	private function redirection(ch: String, next: String): Void {
		if (~/^\d+$/.match(_word)) {
			_word = '';
			_open = false;
		} else {
			flushWord();
		}
		if (next == '(') {
			nestedParen();
		} else if (ch == '>') {
			_redirect = Output;
			_i += next == '>' || next == '|' ? 2 : 1;
			if (_src.charAt(_i) == '&') _i++;
		} else if (next == '<' && _src.charAt(_i + 2) == '<') {
			_redirect = HereString;
			_i += TRIPLE_REDIRECT_WIDTH;
		} else if (next == '<') {
			_redirect = Heredoc;
			_i += _src.charAt(_i + 2) == '-' ? TRIPLE_REDIRECT_WIDTH : 2;
		} else {
			_redirect = next == '&' ? HereString : Input;
			_i += next == '&' ? 2 : 1;
		}
	}

	private function flushWord(): Void {
		if (!_open) return;
		switch _redirect {
			case null:
				_stage.words.push(_word);
			case Input:
				_stage.inputs.push(_word);
			case Heredoc:
				_heredocs.push(_word);
			case Output, HereString:
		}
		_redirect = null;
		_word = '';
		_open = false;
	}

	private function endStage(): Void {
		flushWord();
		if (_stage.words.length > 0 || _stage.inputs.length > 0 || _stage.nested.length > 0) _pipeline.push(_stage);
		_stage = { words: [], inputs: [], nested: [] };
	}

	private function endStatement(): Void {
		endStage();
		if (_pipeline.length > 0) _statements.push(_pipeline);
		_pipeline = [];
	}

	private function skipHeredocs(): Void {
		for (tag in _heredocs.splice(0, _heredocs.length)) while (_src.charAt(_i) != '') {
			final newline: Int = _src.indexOf('\n', _i);
			final end: Int = newline == -1 ? _src.length : newline;
			final line: String = ~/^\t+|\r$/g.replace(_src.substring(_i, end), '');
			_i = end + 1;
			if (line == tag) break;
		}
	}

}
