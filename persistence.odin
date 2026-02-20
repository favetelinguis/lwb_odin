package main

import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"

AST_FILE_PATH :: "rental.json"

// ─── Serialization ───

serialize_ast :: proc(root: ^Ast_Object) -> string {
	b := strings.builder_make()
	serialize_object(&b, root, 0)
	strings.write_byte(&b, '\n')
	return strings.to_string(b)
}

serialize_object :: proc(b: ^strings.Builder, obj: ^Ast_Object, indent: int) {
	if obj == nil {
		strings.write_string(b, "null")
		return
	}
	write_indent(b, indent)
	strings.write_string(b, "{\n")

	// concept
	write_indent(b, indent + 1)
	strings.write_string(b, "\"concept\": \"")
	strings.write_string(b, concept_to_string(obj.concept))
	strings.write_string(b, "\",\n")

	// id
	write_indent(b, indent + 1)
	strings.write_string(b, "\"id\": \"")
	escape_json_string(b, obj.id)
	strings.write_string(b, "\",\n")

	// settings
	write_indent(b, indent + 1)
	strings.write_string(b, "\"settings\": {\n")

	count := len(obj.settings)
	i := 0
	for key, val in obj.settings {
		write_indent(b, indent + 2)
		strings.write_byte(b, '"')
		escape_json_string(b, key)
		strings.write_string(b, "\": ")
		serialize_value(b, val, indent + 2)
		i += 1
		if i < count {
			strings.write_byte(b, ',')
		}
		strings.write_byte(b, '\n')
	}

	write_indent(b, indent + 1)
	strings.write_string(b, "}\n")

	write_indent(b, indent)
	strings.write_byte(b, '}')
}

serialize_value :: proc(b: ^strings.Builder, val: Setting_Value, indent: int) {
	switch v in val {
	case string:
		strings.write_byte(b, '"')
		escape_json_string(b, v)
		strings.write_byte(b, '"')
	case bool:
		strings.write_string(b, "true" if v else "false")
	case int:
		strings.write_string(b, fmt.tprintf("%d", v))
	case f64:
		strings.write_string(b, fmt.tprintf("%g", v))
	case ^Ast_Object:
		strings.write_byte(b, '\n')
		serialize_object(b, v, indent + 1)
	case [dynamic]^Ast_Object:
		strings.write_string(b, "[\n")
		for child, i in v {
			serialize_object(b, child, indent + 1)
			if i < len(v) - 1 {
				strings.write_byte(b, ',')
			}
			strings.write_byte(b, '\n')
		}
		write_indent(b, indent)
		strings.write_byte(b, ']')
	case Ast_Reference:
		strings.write_string(b, "{\"ref\": \"")
		escape_json_string(b, v.ref)
		strings.write_string(b, "\"}")
	}
}

escape_json_string :: proc(b: ^strings.Builder, s: string) {
	for ch in s {
		switch ch {
		case '"':
			strings.write_string(b, "\\\"")
		case '\\':
			strings.write_string(b, "\\\\")
		case '\n':
			strings.write_string(b, "\\n")
		case '\r':
			strings.write_string(b, "\\r")
		case '\t':
			strings.write_string(b, "\\t")
		case:
			if ch < 0x20 {
				strings.write_string(b, fmt.tprintf("\\u%04x", int(ch)))
			} else {
				strings.write_rune(b, ch)
			}
		}
	}
}

concept_to_string :: proc(c: Concept) -> string {
	switch c {
	case .Record_Type:         return "Record_Type"
	case .Data_Attribute:      return "Data_Attribute"
	case .Number:              return "Number"
	case .Attribute_Reference: return "Attribute_Reference"
	case .Binary_Expression:   return "Binary_Expression"
	case .Placeholder:         return "Placeholder"
	case .Business_Rule:       return "Business_Rule"
	case .Increment_Effect:    return "Increment_Effect"
	}
	return "Unknown"
}

string_to_concept :: proc(s: string) -> (Concept, bool) {
	switch s {
	case "Record_Type":         return .Record_Type, true
	case "Data_Attribute":      return .Data_Attribute, true
	case "Number":              return .Number, true
	case "Attribute_Reference": return .Attribute_Reference, true
	case "Binary_Expression":   return .Binary_Expression, true
	case "Placeholder":         return .Placeholder, true
	case "Business_Rule":       return .Business_Rule, true
	case "Increment_Effect":    return .Increment_Effect, true
	}
	return .Record_Type, false
}

@(private = "file")
write_indent :: proc(b: ^strings.Builder, level: int) {
	for _ in 0 ..< level {
		strings.write_string(b, "  ")
	}
}

// ─── Deserialization ───

deserialize_ast :: proc(data: []u8, allocator: mem.Allocator) -> (^Ast_Object, bool) {
	parsed, err := json.parse(data)
	if err != nil {
		fmt.println("JSON parse error:", err)
		return nil, false
	}
	defer json.destroy_value(parsed)

	obj, ok := parsed.(json.Object)
	if !ok do return nil, false
	return deserialize_object(obj, allocator)
}

deserialize_object :: proc(obj: json.Object, allocator: mem.Allocator) -> (^Ast_Object, bool) {
	// Extract concept
	concept_val, has_concept := obj["concept"]
	if !has_concept do return nil, false
	concept_str, is_str := concept_val.(json.String)
	if !is_str do return nil, false
	concept, concept_ok := string_to_concept(concept_str)
	if !concept_ok {
		fmt.println("Unknown concept:", concept_str)
		return nil, false
	}

	// Extract id
	id_val, has_id := obj["id"]
	if !has_id do return nil, false
	id_str, id_is_str := id_val.(json.String)
	if !id_is_str do return nil, false

	// Create AST object manually (don't use make_ast_object to avoid incrementing next_id)
	ast_obj := new(Ast_Object, allocator)
	ast_obj.id = strings.clone(id_str, allocator)
	ast_obj.concept = concept
	ast_obj.settings = make(map[string]Setting_Value, allocator = allocator)

	// Extract settings
	settings_val, has_settings := obj["settings"]
	if has_settings {
		settings_obj, is_obj := settings_val.(json.Object)
		if is_obj {
			for key, val in settings_obj {
				setting, ok := deserialize_setting_value(val, allocator)
				if ok {
					arena_key := strings.clone(key, allocator)
					ast_obj.settings[arena_key] = setting
				}
			}
		}
	}

	return ast_obj, true
}

deserialize_setting_value :: proc(val: json.Value, allocator: mem.Allocator) -> (Setting_Value, bool) {
	switch v in val {
	case json.Null:
		return nil, false
	case json.String:
		return strings.clone(v, allocator), true
	case json.Boolean:
		return bool(v), true
	case json.Integer:
		return int(v), true
	case json.Float:
		// Check if it's actually an integer value
		int_val := int(v)
		if f64(int_val) == v {
			return int_val, true
		}
		return f64(v), true
	case json.Object:
		// Check if it's a reference: {"ref": "..."}
		if ref_val, has_ref := v["ref"]; has_ref {
			if ref_str, is_str := ref_val.(json.String); is_str {
				return Ast_Reference{ref = strings.clone(ref_str, allocator)}, true
			}
		}
		// Check if it's a nested AST object: {"concept": "...", ...}
		if _, has_concept := v["concept"]; has_concept {
			child, ok := deserialize_object(v, allocator)
			if ok {
				return child, true
			}
		}
		return nil, false
	case json.Array:
		children := make([dynamic]^Ast_Object, allocator = allocator)
		for elem in v {
			elem_obj, is_obj := elem.(json.Object)
			if !is_obj do continue
			child, ok := deserialize_object(elem_obj, allocator)
			if ok {
				append(&children, child)
			}
		}
		return children, true
	}
	return nil, false
}

// ─── File I/O ───

save_ast_to_file :: proc(root: ^Ast_Object, filepath: string) -> bool {
	data := serialize_ast(root)
	ok := os.write_entire_file(filepath, transmute([]u8)data)
	if ok {
		fmt.println("Saved AST to", filepath)
	} else {
		fmt.println("Failed to save AST to", filepath)
	}
	return ok
}

load_ast_from_file :: proc(filepath: string, allocator: mem.Allocator) -> (^Ast_Object, bool) {
	data, ok := os.read_entire_file(filepath)
	if !ok {
		fmt.println("Failed to read", filepath)
		return nil, false
	}
	defer delete(data)
	return deserialize_ast(data, allocator)
}
