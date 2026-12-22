extends RefCounted
## Loads the compact Starfall JSON-LD profile and indexes records by gameplay ID.

static var _json_tokens := RegEx.create_from_string(
	r'"(?:[^"\\]|\\.)*"|(-?(?:0|[1-9][0-9]*))((?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)')

static func load_records(asset: JSON, record_type: String, keep_id := true) -> Dictionary:
	var records := {}
	for record in _read_graph(asset):
		if not record is Dictionary or record.get("@type") != "robos:" + record_type:
			push_error("%s contains an unexpected record type" % asset.resource_path)
			return {}
		var id: Variant = record.get("id")
		if not id is String or id.is_empty() or records.has(id):
			push_error("%s contains a missing or duplicate ID: %s" % [asset.resource_path, id])
			return {}
		record.erase("@id")
		record.erase("@type")
		if not keep_id:
			record.erase("id")
		records[id] = _decode(record)
	return records

static func load_tables(asset: JSON) -> Dictionary:
	var tables := {}
	for table in _read_graph(asset):
		if not table is Dictionary or table.get("@type") != "robos:RTSConfigTable":
			push_error("%s contains an unexpected table type" % asset.resource_path)
			return {}
		var id: Variant = table.get("id")
		if not id is String or id.is_empty() or tables.has(id) or not table.has("value"):
			push_error("%s contains an invalid configuration table: %s" % [asset.resource_path, id])
			return {}
		tables[id] = _decode(table.value)
	return tables

static func _read_graph(asset: JSON) -> Array:
	var path := asset.resource_path
	var source := FileAccess.get_file_as_string(path)
	# JSON.parse represents all JSON numbers as floats. Keep integer tokens as
	# integers for dictionary keys, enum values and Variant callers. Skip quoted
	# strings so digits in IDs, paths and dialogue are left alone.
	var parts := PackedStringArray()
	var cursor := 0
	for token in _json_tokens.search_all(source):
		if token.get_string(1).is_empty() or not token.get_string(2).is_empty():
			continue
		parts.append(source.substr(cursor, token.get_start() - cursor))
		parts.append('{"@type":"robos:RTSIntegerToken","number":"%s"}' % token.get_string(1))
		cursor = token.get_end()
	parts.append(source.substr(cursor))
	var parser := JSON.new()
	if parser.parse("".join(parts)) != OK:
		push_error("%s:%d: %s" % [path, parser.get_error_line(), parser.get_error_message()])
		return []
	var document: Variant = parser.data
	if not document is Dictionary or not document.get("@graph") is Array:
		push_error("%s must contain a JSON-LD @graph array" % path)
		return []
	return document["@graph"]

static func _decode(value: Variant) -> Variant:
	if value is Array:
		return value.map(_decode)
	if not value is Dictionary:
		return value
	match value.get("@type", ""):
		"robos:RTSIntegerToken":
			return int(value.number)
		"robos:RTSInfinity":
			return -INF if value.negative else INF
		"robos:RTSMapPoint":
			return Vector2(_decode(value.x), _decode(value.y))
		"robos:RTSGridSize":
			return Vector2i(_decode(value.x), _decode(value.y))
		"robos:RTSWorldPoint":
			return Vector3(_decode(value.x), _decode(value.y), _decode(value.z))
		"robos:RTSGridPoint3D":
			return Vector3i(_decode(value.x), _decode(value.y), _decode(value.z))
		"robos:RTSColor":
			if value.has("hex"):
				return Color(value.hex)
			return Color(_decode(value.red), _decode(value.green), _decode(value.blue), _decode(value.alpha))
		"robos:RTSKeyedValues":
			var indexed := {}
			for pair in value.entries:
				indexed[_decode(pair[0])] = _decode(pair[1])
			return indexed
	var decoded := {}
	for key in value:
		decoded[key] = _decode(value[key])
	return decoded
