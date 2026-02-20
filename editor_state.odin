package main

import "core:strings"
import mu "vendor:microui"

// ---------- Parent tracking for expression editing ----------

Parent_Info :: struct {
	object:      ^Ast_Object,
	setting_key: string,
}

// ---------- Constants ----------

ATTRIBUTE_TYPES :: [?]string{"amount", "percentage", "date range", "boolean"}

// ---------- Types ----------

MAX_BUFFERS :: 64

Buffer_Key :: struct {
	object_id:   string,
	setting_key: string,
}

Text_Buffer :: struct {
	buf: [256]u8,
	len: int,
}

Edit_Buffer_Pool :: struct {
	text_buffers:  [MAX_BUFFERS]Text_Buffer,
	number_values: [MAX_BUFFERS]mu.Real,
	bool_values:   [MAX_BUFFERS]bool,
	text_count:    int,
	number_count:  int,
	bool_count:    int,
	text_index:    map[Buffer_Key]int,
	number_index:  map[Buffer_Key]int,
	bool_index:    map[Buffer_Key]int,
}

// ---------- Global state ----------

buffer_pool: Edit_Buffer_Pool

// ---------- Init ----------

init_editor_state :: proc() {
	buffer_pool.text_index = make(map[Buffer_Key]int)
	buffer_pool.number_index = make(map[Buffer_Key]int)
	buffer_pool.bool_index = make(map[Buffer_Key]int)
}

reset_editor_state :: proc() {
	buffer_pool.text_count = 0
	buffer_pool.number_count = 0
	buffer_pool.bool_count = 0
	clear(&buffer_pool.text_index)
	clear(&buffer_pool.number_index)
	clear(&buffer_pool.bool_index)
}

// ---------- Buffer accessors ----------

get_text_buffer :: proc(obj: ^Ast_Object, key: string) -> ^Text_Buffer {
	bk := Buffer_Key{obj.id, key}
	if idx, ok := buffer_pool.text_index[bk]; ok {
		return &buffer_pool.text_buffers[idx]
	}
	idx := buffer_pool.text_count
	buffer_pool.text_count += 1
	buffer_pool.text_index[bk] = idx
	buf := &buffer_pool.text_buffers[idx]
	sync_text_from_ast(buf, setting_string(obj, key))
	return buf
}

get_number_value :: proc(obj: ^Ast_Object, key: string) -> ^mu.Real {
	bk := Buffer_Key{obj.id, key}
	if idx, ok := buffer_pool.number_index[bk]; ok {
		return &buffer_pool.number_values[idx]
	}
	idx := buffer_pool.number_count
	buffer_pool.number_count += 1
	buffer_pool.number_index[bk] = idx
	ptr := &buffer_pool.number_values[idx]
	sync_number_from_ast(ptr, obj, key)
	return ptr
}

get_bool_value :: proc(obj: ^Ast_Object, key: string) -> ^bool {
	bk := Buffer_Key{obj.id, key}
	if idx, ok := buffer_pool.bool_index[bk]; ok {
		return &buffer_pool.bool_values[idx]
	}
	idx := buffer_pool.bool_count
	buffer_pool.bool_count += 1
	buffer_pool.bool_index[bk] = idx
	ptr := &buffer_pool.bool_values[idx]
	val, has := obj.settings[key]
	if has {
		if b, is_bool := val.(bool); is_bool {
			ptr^ = b
		}
	}
	return ptr
}

// ---------- Sync helpers ----------

sync_text_from_ast :: proc(buf: ^Text_Buffer, value: string) {
	n := min(len(value), len(buf.buf))
	copy(buf.buf[:n], value[:n])
	buf.len = n
}

write_text_to_ast :: proc(obj: ^Ast_Object, key: string, buf: ^Text_Buffer) {
	src := string(buf.buf[:buf.len])
	obj.settings[key] = strings.clone(src, ast_allocator)
}

sync_number_from_ast :: proc(ptr: ^mu.Real, obj: ^Ast_Object, key: string) {
	val, ok := obj.settings[key]
	if !ok {
		ptr^ = 0
		return
	}
	switch v in val {
	case f64:
		ptr^ = mu.Real(v)
	case int:
		ptr^ = mu.Real(v)
	case string, bool, ^Ast_Object, [dynamic]^Ast_Object, Ast_Reference:
		ptr^ = 0
	}
}

write_number_to_ast :: proc(obj: ^Ast_Object, key: string, val: mu.Real, is_int: bool) {
	if is_int {
		obj.settings[key] = int(val)
	} else {
		obj.settings[key] = f64(val)
	}
}

// ---------- Widget helpers ----------

ast_textbox :: proc(ctx: ^mu.Context, obj: ^Ast_Object, key: string) -> mu.Result_Set {
	mu.push_id(ctx, obj.id)
	defer mu.pop_id(ctx)

	buf := get_text_buffer(obj, key)
	id := mu.get_id(ctx, key)
	r := mu.layout_next(ctx)

	// Sync from AST when widget is not focused
	if ctx.focus_id != id {
		sync_text_from_ast(buf, setting_string(obj, key))
	}

	res := mu.textbox_raw(ctx, buf.buf[:], &buf.len, id, r)

	if .SUBMIT in res || .CHANGE in res {
		write_text_to_ast(obj, key, buf)
	}

	return res
}
