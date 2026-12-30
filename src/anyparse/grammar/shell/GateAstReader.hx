package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellBlock;
import anyparse.grammar.shell.ShellCommand;
import anyparse.grammar.shell.ShellCommandWordPart;
import anyparse.grammar.shell.ShellDoublePart;
import anyparse.grammar.shell.ShellIncompleteWord;
import anyparse.grammar.shell.ShellLoopBody;
import anyparse.grammar.shell.ShellPrefixItem;
import anyparse.grammar.shell.ShellWordPart;
import anyparse.query.cli.gate.GatePaths.HookStage;
import anyparse.runtime.ParseError;

using StringTools;

private typedef ShellAccessCommands = { final stages: Array<ShellAccessStage>; var nextScope: Int; }

/** A shell command, its invocation words, and its file redirection targets. */
typedef ShellAccessStage = {
	final command: ShellCommand;
	final scope: Array<Int>;
	final words: Array<Null<String>>;
	final inputs: Array<Null<String>>;
	final outputs: Array<ShellOutputTarget>;
}

/** A file target resolved from a shell redirection, with its relation to standard output. */
typedef ShellOutputTarget = { final path: Null<String>; final stdout: Bool; }

/**
 * Projected shell stages and AST facts that span their boundaries.
 */
typedef GateAstProjection = { final statements: Array<Array<GateAstStage>>; final hasLoop: Bool; };

/** The projected stage and the words belonging to its parsed simple invocation. */
typedef GateAstStage = {
	> HookStage,
	var invocation: Array<String>;
	final outputs: Array<String>;
	var fileInput: Bool;
	var pipeSource: Null<GateAstStage>;
};

/**
 * The one answer to "how does the generated shell AST become gate stages and nested command spellings?"
 * Projection retains the gate's word and redirect conventions at recovered syntax.
 */
@:nullSafety(Strict) final class GateAstReader {

	private final _statements: Array<Array<GateAstStage>> = [];
	private final _commands: Null<ShellAccessCommands>;
	private final _includeWriteStages: Bool;

	private var _scope: Array<Int> = [0];
	private var _accessStage: Null<ShellAccessStage> = null;
	private var _dynamicWord: Bool = false;
	private var _pipeline: Null<Array<GateAstStage>> = null;

	private var _stage: GateAstStage = {
		words: [],
		inputs: [],
		nested: [],
		invocation: [],
		outputs: [],
		fileInput: false,
		pipeSource: null
	};

	private var _redirect: Null<Bool> = null;
	private var _hasLoop: Bool = false;

	private function new(?commands: ShellAccessCommands, includeWriteStages: Bool = false) {
		_commands = commands;
		_includeWriteStages = includeWriteStages;
	}

	private function read(list: ShellList): Array<Array<GateAstStage>> {
		readBody(list.body);
		for (fragment in list.fragments) {
			switch fragment.token {
				case Pipe(_):
					endStage();
				case Conditional(_), Separator(_), EmptySubshell(_):
					endStatement();
			}
			readBody(fragment.next);
		}
		endStatement();
		return _statements;
	}

	private function readBody(body: Null<ShellListBody>): Void {
		if (body == null) return;
		readList(body.first, body.rest);
		if (body.end != null) endStatement();
	}

	private function readList(first: ShellAndOr, rest: Array<ShellListLink>): Void {
		readAndOr(first);
		for (link in rest) {
			endStatement();
			readAndOr(link.next);
		}
	}

	private function readAndOr(list: ShellAndOr): Void {
		readPipeline(list.first);
		for (link in list.rest) {
			endStatement();
			readPipeline(link.next);
		}
	}

	private function readPipeline(pipeline: ShellPipeline): Void {
		final negation: String = pipeline.negation.token;
		if (negation != '') addWord(negation);
		readCommand(pipeline.first);
		for (link in pipeline.rest) {
			final producer: GateAstStage = _stage;
			switch link.after {
				case WithBreak(_):
					endStatement();
				case _:
					endStage();
			}
			switch link.next {
				case Command(command):
					readCommand(command);
					_stage.pipeSource = producer;
				case DetachedLoopEnd(keyword):
					addWord(keyword);
			}
		}
	}

	private function readCommand(command: ShellCommand): Void {
		final access: Null<ShellAccessStage> = _commands == null ? null : {
			command: command,
			scope: _scope,
			words: [],
			inputs: [],
			outputs: []
		};
		switch command {
			case Simple(simple):
				_accessStage = access;
				final invocation: Null<ShellInvocation> = switch simple.command {
					case Invoked(invoked): invoked;
					case Prefixed(prefixed):
						readPrefix(prefixed.first.item);
						for (prefix in prefixed.prefixes) readPrefix(prefix.item);
						prefixed.invocation;
				};
				if (invocation != null) readInvocation(invocation);
			case Compound(compound), Function({ body: compound }):
				readBlock(compound.block);
				_accessStage = access;
				for (redirect in compound.redirects) switch redirect.item {
					case Redirected(redirection): readRedirect(redirection);
					case Heredoc(_): _redirect = null;
				}
		}
		if (_commands != null && access != null) _commands.stages.push(access);
		_accessStage = null;
	}

	private function readBlock(block: ShellBlock): Void {
		switch block {
			case Subshell(body):
				final parent: Array<Int> = _scope;
				_scope = childScope();
				endStatement();
				readList(body.body.first, body.body.rest);
				endStatement();
				_scope = parent;
			case Group(body):
				readList(body.first, body.rest);
				endStatement();
			case If(branches):
				readBranch(branches.branch);
				for (branch in branches.elifs) readBranch(branch.branch);
				switch branches.tail {
					case Else(clause): readControlList(clause.body.body);
					case Fi(_):
				}
			case While({ loop: loop }), Until({ loop: loop }):
				_hasLoop = true;
				readControlList(loop.condition.body);
				readLoopBody(Do(loop.body));
			case For({ keyword: keyword, form: Words(loop) }):
				_hasLoop = true;
				readWordLoop(keyword, loop);
			case Select(selection):
				readWordLoop(selection.keyword, selection.loop);
			case For({ form: Arithmetic(loop) }):
				_hasLoop = true;
				readLoopBody(loop.body);
			case Case(selection):
				readWord(selection.subject.word);
				for (arm in selection.arms) switch arm.contents {
					case Commands(commands): readControlList(commands.body);
					case Empty(_):
				}
			case Conditional(expression):
				addWord(expression.open);
				readConditionalElement(expression.first);
				for (element in expression.rest) readConditionalElement(element);
				addWord(expression.close);
			case Arithmetic(command):
				readArithmetic(command.expression);
		}
	}

	private function readConditionalElement(element: ShellConditionalElement): Void {
		switch element.token {
			case Symbol(text):
				addWord(text);
			case Word(word):
				readWord(word.word);
		}
	}

	private function readWordLoop(keyword: String, loop: ShellWordLoop): Void {
		addWord(keyword);
		addWord(loop.variable);
		switch loop.header {
			case Explicit(header):
				addWord(header.keyword);
				for (word in header.words) readWord(word.word.word);
			case Implicit(_):
		}
		readLoopBody(loop.body);
	}

	private function readLoopBody(body: ShellLoopBody): Void {
		switch body {
			case Do(group):
				readControlList(group.body.body);
			case Braced(group):
				endStatement();
				readList(group.first, group.rest);
				endStatement();
		}
	}

	private function readBranch(branch: ShellIfBranch): Void {
		readControlList(branch.condition.body);
		readControlList(branch.body.body);
	}

	private function readControlList(body: ShellControlListBody): Void {
		endStatement();
		readList(body.first, body.rest);
		endStatement();
	}

	private function readPrefix(prefix: ShellPrefixItem): Void {
		switch prefix {
			case Assigned(assignment):
				addWord(assignment.binding + (readParts(assignment.value) ?? ''));
			case Redirected(redirect):
				readRedirect(redirect);
			case Heredoc(_):
				_redirect = null;
		}
	}

	private function readInvocation(invocation: ShellInvocation): Void {
		final words: Array<String> = [];
		readWord(invocation.name.word, null, words);
		for (argument in invocation.arguments) switch argument.item {
			case Word(word):
				readWord(word.word, null, words);
			case Redirected(redirect):
				readRedirect(redirect);
			case Heredoc(_):
				_redirect = null;
		}
		_stage.invocation = words;
	}

	private function readRedirect(redirect: ShellRedirection): Void {
		// A targetless redirect stays pending at the next stage or statement boundary.
		_redirect = (redirect.token: String) == '<';
		if (redirect.target != null) readWord(redirect.target.word, redirect);
	}

	private function addWord(word: String): Void {
		switch _redirect {
			case null:
				_stage.words.push(word);
			case true:
				_stage.inputs.push(word);
			case false:
		}
		_redirect = null;
	}

	private function readWord(word: ShellListWord, ?redirect: ShellRedirection, ?invocation: Array<String>): Void {
		_dynamicWord = false;
		final text: Null<String> = readParts([word.first].concat(word.rest));
		if (text != null) addWord(text);
		invocation?.push(text ?? '');
		final path: Null<String> = _dynamicWord ? null : text;
		final access: Null<ShellAccessStage> = _accessStage;
		if (redirect == null) {
			access?.words.push(path);
			return;
		}
		final token: String = (redirect.token: String).replace('\\\r\n', '').replace('\\\n', '');
		final descriptor: String = redirect.descriptor;
		switch token {
			case '<', '<>':
				if (token == '<') access?.inputs.push(path);
				if (descriptor == '' || descriptor == '0') _stage.fileInput = true;
				if (token == '<>' && text != null) _stage.outputs.push(text);
			case '>', '>>', '>|', '&>', '&>>':
				access?.outputs.push({ path: path, stdout: token.startsWith('&') || descriptor == '' || descriptor == '1' });
				if (text != null) _stage.outputs.push(text);
		}
	}

	private function readParts(parts: Array<ShellCommandWordPart>): Null<String> {
		var text: Null<String> = null;
		for (part in parts) {
			final value: Null<String> = switch part {
				case ContinuedLine: null;
				case Incomplete(word):
					_dynamicWord = true;
					readIncomplete(word);
				case Part(value): readPart(value);
			}
			if (value != null) text = (text ?? '') + value;
		}
		return text;
	}

	private function readPart(part: ShellWordPart): Null<String> {
		return switch part {
			case Unquoted(text): text;
			case Escaped(text):
				final value: String = (text: String).substr(1);
				value == '\n' ? null : value;
			case Quoted(Single(items)): items.join('');
			case Quoted(Double(items)): readDouble(items);
			case Quoted(AnsiC(_)):
				final spelling: String = ShellWordWriter.writeShellWordPartNode(part, ShellWordFormat.WRITE_OPTIONS);
				'$$${spelling.substring(2, spelling.length - 1)}';
			case Expanded(Arithmetic(_)):
				_dynamicWord = true;
				'';
			case Expanded(expansion):
				final projected: Null<ShellExpansion> = projectExpansion(expansion);
				projected == null ? '' : ShellWordWriter.writeShellWordPartNode(Expanded(projected), ShellWordFormat.WRITE_OPTIONS);
			case Process(_):
				_dynamicWord = true;
				readProcess(ShellWordWriter.writeShellWordPartNode(part, ShellWordFormat.WRITE_OPTIONS));
				null;
		};
	}

	private function readDouble(parts: Array<ShellDoublePart>): String {
		final word: StringBuf = new StringBuf();
		for (part in projectDoubleParts(parts)) switch part {
			case Escaped(text):
				final value: String = (text: String).substr(1);
				if (value != '\n') word.add(value);
			case _:
				word.add(ShellWordWriter.writeShellDoublePartNode(part, ShellWordFormat.WRITE_OPTIONS));
		}
		return word.toString();
	}

	private function projectExpansion(expansion: ShellExpansion): Null<ShellExpansion> {
		_dynamicWord = true;
		return switch expansion {
			case Command(_):
				addNested(ShellWordWriter.writeShellWordPartNode(Expanded(expansion), ShellWordFormat.WRITE_OPTIONS), 2, 1);
				null;
			case Backtick(_):
				addNested(ShellWordWriter.writeShellWordPartNode(Expanded(expansion), ShellWordFormat.WRITE_OPTIONS), 1, 1);
				null;
			case BracedParameter(parts): BracedParameter(projectParameterParts(parts));
			case _: expansion;
		};
	}

	private function projectParameterParts(parts: Array<ShellParameterPart>): Array<ShellParameterPart> {
		final projected: Array<ShellParameterPart> = [];
		for (part in parts) switch part {
			case Expanded(expansion):
				final value: Null<ShellExpansion> = projectExpansion(expansion);
				if (value != null) projected.push(Expanded(value));
			case Quoted(Double(items)):
				projected.push(Text(readDouble(items)));
			case _:
				projected.push(part);
		}
		return projected;
	}

	private function projectDoubleParts(parts: Array<ShellDoublePart>): Array<ShellDoublePart> {
		final projected: Array<ShellDoublePart> = [];
		for (part in parts) switch part {
			case Expanded(expansion):
				final value: Null<ShellExpansion> = projectExpansion(expansion);
				if (value != null) projected.push(Expanded(value));
			case DefaultParameter(parameter):
				_dynamicWord = true;
				projected.push(DefaultParameter(projectDoubleParameter(parameter)));
			case _:
				projected.push(part);
		}
		return projected;
	}

	private function projectDoubleParameter(parameter: ShellDoubleParameter): ShellDoubleParameter {
		final parts: Array<ShellDoubleParameterPart> = switch parameter.body {
			case BracedParameter(items): items;
		};
		final projected: Array<ShellDoubleParameterPart> = [];
		for (part in parts) switch part {
			case Expanded(expansion):
				final value: Null<ShellExpansion> = projectExpansion(expansion);
				if (value != null) projected.push(Expanded(value));
			case DefaultParameter(nested):
				projected.push(DefaultParameter(projectDoubleParameter(nested)));
			case Double(items):
				projected.push(Text(readDouble(items)));
			case _:
				projected.push(part);
		}
		return { start: parameter.start, body: BracedParameter(projected) };
	}

	private function readArithmetic(parts: Array<ShellCommandPart>): Void {
		for (part in parts) switch part {
			case Expanded(expansion):
				projectExpansion(expansion);
			case Quoted(Double(items)):
				projectDoubleParts(items);
			case Parenthesized(items):
				readArithmetic(items);
			case _:
		}
	}

	private function readIncomplete(word: ShellIncompleteWord): String {
		return switch word {
			case Single(body): body.items.join('');
			case Double(body): readDouble(body.items);
			case Backtick(_):
				addNested(writeIncomplete(word), 1, 0);
				'';
			case Command(_):
				// Recovery treats the last character of an unclosed command substitution as its delimiter.
				addNested(writeIncomplete(word), 2, 1);
				'';
		};
	}

	private function addNested(spelling: String, lead: Int, trail: Int): Void {
		_stage.nested.push(nestedBody(spelling, lead, trail));
	}

	private function endStage(): Void {
		if (hasReadContext(_stage) || (_includeWriteStages && _stage.outputs.length > 0)) {
			final active: Array<GateAstStage> = _pipeline ?? [];
			if (_pipeline == null) {
				_pipeline = active;
				_statements.push(active);
			}
			active.push(_stage);
		}
		_stage = {
			words: [],
			inputs: [],
			nested: [],
			invocation: [],
			outputs: [],
			fileInput: false,
			pipeSource: null
		};
	}

	private function endStatement(): Void {
		endStage();
		_pipeline = null;
	}

	private function childScope(): Array<Int> {
		final commands: Null<ShellAccessCommands> = _commands;
		return commands == null ? _scope : _scope.concat([++commands.nextScope]);
	}

	private function readProcess(spelling: String): Void {
		final body: String = nestedBody(spelling, 2, 1);
		_stage.nested.push(body);
		switch _commands {
			case null:
			case commands:
				final list: ShellList = try ShellListParser.parse(body) catch (_: ParseError) return;
				final nested: GateAstReader = new GateAstReader(commands);
				nested._scope = childScope();
				nested.read(list);
		}
	}

	/** Stages with no words, file inputs or nested commands are invisible to the read gate. */
	public static inline function hasReadContext(stage: HookStage): Bool
		return stage.words.length > 0 || stage.inputs.length > 0 || stage.nested.length > 0;

	public static function parse(source: String): Array<Array<HookStage>>
		return project(source)
			.statements.map(statement -> statement.map(stage -> { words: stage.words, inputs: stage.inputs, nested: stage.nested }));

	/** The same projection with each parsed command and its file output targets retained for access auditing. */
	public static function readCommands(source: String): Array<ShellAccessStage> {
		final commands: Array<ShellAccessStage> = [];
		new GateAstReader({ stages: commands, nextScope: 0 }).read(ShellListParser.parse(source));
		return commands;
	}

	/** Preserve loop presence and optionally retain stages consisting only of file writes. */
	public static function project(source: String, includeWriteStages: Bool = false): GateAstProjection {
		final reader: GateAstReader = new GateAstReader(null, includeWriteStages);

		final statements: Array<Array<GateAstStage>> = reader.read(ShellListParser.parse(source));
		return { statements: statements, hasLoop: reader._hasLoop };
	}

	private static function writeIncomplete(word: ShellIncompleteWord): String {
		return ShellListWriter.writeShellListWordNode({ first: Incomplete(word), rest: [] }, ShellWordFormat.WRITE_OPTIONS);
	}

	private static function nestedBody(spelling: String, lead: Int, trail: Int): String {
		return spelling.substring(lead, Std.int(Math.max(lead, spelling.length - trail)));
	}

}
