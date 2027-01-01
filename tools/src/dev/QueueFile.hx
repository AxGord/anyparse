package dev;

import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import haxe.Exception;

using StringTools;

/** A note on a queue line: who wrote it, when, and what it says. */
typedef QueueNote = { final from: String; final date: String; final text: String; }

/** One line of the queue file, the fields every consumer asks for; a field the line lacks is empty. */
typedef QueueLine = {

	final id: String;
	final status: String;
	final owner: String;
	final priority: String;

	/** The number the line is scored by, as written. */
	final difficulty: String;

	final kind: String;

	/** The workflow the line names instead of the queue's own. */
	final workflow: String;

	/** The other repository the line belongs to. */
	final repo: String;

	final text: String;
	final ended: String;
	final base: String;
	final touches: Array<String>;
	final sweep: String;
	final after: Array<String>;
	final notes: Array<QueueNote>;

	/** The line runs alone (`exclusive: true`). */
	final exclusive: Bool;

	/** The step the parent owes when the line ends (`on_end_tell_parent`). */
	final onEndTellParent: String;

	/** The branch of origin a cloud run of the line gave its result on (`cloud_result`); the engine writes it, and it stays for good. */
	final cloudResult: String;

}

/**
 * The one answer to "what does the queue file say about a line": reads the `tasks:` list of the queue (`.claude/batch/queue.yaml`)
 * into `QueueLine`s. The project has no YAML grammar; this reads only the shape the queue tools write — a two-space `- id:` entry,
 * four-space `key: value` fields, a `|-` block for `text`, a flow list for `touches` / `after` (`QueueFlowList`), `- from:`
 * entries for `notes`, each text on one line.
 */
@:nullSafety(Strict) final class QueueFile {

	private static final ENTRY: String = '  - id: ';
	private static final FIELD: EReg = ~/^    ([a-z_]+):(.*)$/;
	private static final NOTE_FROM: String = '      - from: ';
	private static final NOTE_FIELD: EReg = ~/^        ([a-z_]+): (.*)$/;

	/** The line `id` of `queue` (the file's text), or null when it has none. */
	public static function find(queue: String, id: String): Null<QueueLine> {
		for (line in read(queue)) if (line.id == id) return line;
		return null;
	}

	/** Every line of `queue`'s `tasks:` list, in file order. */
	public static function read(queue: String): Array<QueueLine> {
		final rows: Array<String> = queue.split('\n');
		final start: Int = rows.indexOf('tasks:');
		final entries: Array<Array<String>> = [];
		if (start >= 0) for (row in rows.slice(start + 1)) {
			if (row.startsWith(ENTRY)) entries.push([]);
			if (entries.length > 0) entries[entries.length - 1].push(row);
		}
		return entries.map(entry);
	}

	private static function entry(rows: Array<String>): QueueLine {
		final fields: Map<String, String> = [];
		final notes: Array<QueueNote> = [];
		fields['id'] = rows[0].substr(ENTRY.length).trim();
		var index: Int = 1;
		while (index < rows.length) {
			final row: String = rows[index++];
			if (!FIELD.match(row)) continue;
			final key: String = FIELD.matched(1);
			final value: String = FIELD.matched(2).trim();
			final body: Array<String> = [ while (index < rows.length && !FIELD.match(rows[index])) rows[index++] ];
			if (key == 'notes')
				readNotes(body, notes)
			else
				fields[key] = value.startsWith('|') ? body.map(unindent).join('\n').rtrim() : scalar(value);
		}
		return {
			id: field(fields, 'id'),
			status: field(fields, 'status'),
			owner: field(fields, 'owner'),
			priority: field(fields, 'priority'),
			difficulty: field(fields, 'difficulty'),
			kind: field(fields, 'kind'),
			workflow: field(fields, 'workflow'),
			repo: field(fields, 'repo'),
			text: field(fields, 'text'),
			ended: field(fields, 'ended'),
			base: field(fields, 'base'),
			touches: list(fields, 'touches'),
			sweep: field(fields, 'sweep'),
			after: list(fields, 'after'),
			notes: notes,
			exclusive: fields['exclusive'] == 'true',
			onEndTellParent: field(fields, 'on_end_tell_parent'),
			cloudResult: field(fields, 'cloud_result')
		};
	}

	private static function readNotes(rows: Array<String>, into: Array<QueueNote>): Void {
		final maps: Array<Map<String, String>> = [];
		for (row in rows) {
			if (row.startsWith(NOTE_FROM))
				maps.push(['from' => scalar(row.substr(NOTE_FROM.length).trim())])
			else if (maps.length > 0 && NOTE_FIELD.match(row))
				maps[maps.length - 1].set(NOTE_FIELD.matched(1), scalar(NOTE_FIELD.matched(2).trim()));
		}
		for (map in maps) into.push({ from: map.get('from') ?? '', date: map.get('date') ?? '', text: map.get('text') ?? '' });
	}

	/** A plain scalar as written, or the string a double-quoted one spells (JSON escapes). */
	private static function scalar(value: String): String {
		if (value.length < 2 || !value.startsWith('"') || !value.endsWith('"')) return value;
		return try {
			JValueTools.string(JValueParser.parse(value)) ?? value;
		} catch (_: Exception) {
			value;
		}
	}

	/** The items of the flow list under `key`, none when the line lacks it; any other value is refused with the line named. */
	private static function list(fields: Map<String, String>, key: String): Array<String> {
		final value: String = field(fields, key);
		if (value == '') return [];
		final parsed: QueueFlowList = try {
			QueueFlowListParser.parse(value);
		} catch (exception: Exception) {
			throw new Exception('the queue line ${field(fields, 'id')} has no flow list in $key: ${exception.message}');
		}
		return switch parsed {
			case Items(items): items.map(item -> switch item {
				case Quoted(text): (text: String);
				case SingleQuoted(text): text.decoded();
				case Plain(text): (text: String);
			});
		}
	}

	private static function unindent(row: String): String {
		return row.startsWith('      ') ? row.substr(6) : row.trim();
	}

	/** The value under `key`, empty when the line lacks it. */
	private static function field(fields: Map<String, String>, key: String): String {
		return fields[key] ?? '';
	}

}
