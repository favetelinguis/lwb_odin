package main

import "core:fmt"
import mu "vendor:microui"

// Dispatch projection based on AST concept
project_ast :: proc(ctx: ^mu.Context, obj: ^Ast_Object) {
	if obj == nil {
		mu.label(ctx, "<nil>")
		return
	}
	switch obj.concept {
	case .Record_Type:
		project_record_type(ctx, obj)
	case .Data_Attribute, .Number, .Attribute_Reference,
	     .Binary_Expression, .Placeholder, .Business_Rule, .Increment_Effect:
		mu.label(ctx, fmt.tprintf("Unknown concept: %v", obj.concept))
	}
}

// Project a Record Type: keyword + name, then attribute table
project_record_type :: proc(ctx: ^mu.Context, obj: ^Ast_Object) {
	mu.push_id(ctx, obj.id)
	defer mu.pop_id(ctx)

	// Header row: keyword + editable name
	mu.layout_row(ctx, {120, -1}, 25)

	// Draw "Record Type" keyword in a distinct color
	old_text_color := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {100, 100, 220, 255}
	mu.label(ctx, "Record Type")
	ctx.style.colors[.TEXT] = old_text_color

	ast_textbox(ctx, obj, "name")

	// Table header
	mu.layout_row(ctx, {180, 100, 90, 200, 25}, 25)
	old_text2 := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {150, 150, 150, 255}
	mu.label(ctx, "Name")
	mu.label(ctx, "Type")
	mu.label(ctx, "Value Kind")
	mu.label(ctx, "Initial Value")
	mu.label(ctx, "")
	ctx.style.colors[.TEXT] = old_text2

	// Attribute rows — iterate by index since deletion may modify the array
	attrs_val, has_attrs := &obj.settings["attributes"]
	if has_attrs {
		attrs := &attrs_val.([dynamic]^Ast_Object)
		i := 0
		for i < len(attrs) {
			attr := attrs[i]
			deleted := project_attribute(ctx, attr, obj)
			if !deleted {
				i += 1
			}
		}
	}

	// Add Attribute button
	mu.layout_row(ctx, {150}, 25)
	if .SUBMIT in mu.button(ctx, "+ Add Attribute") {
		add_attribute(obj)
	}
}

// Project a single attribute as a table row. Returns true if the attribute was deleted.
project_attribute :: proc(ctx: ^mu.Context, obj: ^Ast_Object, parent: ^Ast_Object) -> bool {
	mu.push_id(ctx, obj.id)
	defer mu.pop_id(ctx)

	mu.layout_row(ctx, {180, 100, 90, 200, 25}, 25)

	// Editable name
	ast_textbox(ctx, obj, "name")

	// Type dropdown
	project_type_dropdown(ctx, obj)

	// Value kind toggle
	value_kind := setting_string(obj, "value_kind")
	if len(value_kind) == 0 do value_kind = "initial"
	kind_popup := fmt.tprintf("kind_%s", obj.id)
	if .SUBMIT in mu.button(ctx, value_kind, opt = {.ALIGN_CENTER}) {
		mu.open_popup(ctx, kind_popup)
	}
	if mu.popup(ctx, kind_popup) {
		mu.layout_row(ctx, {120}, 25)
		for k in ([2]string{"initial", "computed"}) {
			if .SUBMIT in mu.button(ctx, k, opt = {.ALIGN_CENTER}) {
				obj.settings["value_kind"] = k
				mu.get_container(ctx, kind_popup).open = false
			}
		}
	}

	// Initial value / computed placeholder column
	if value_kind == "computed" {
		mu.label(ctx, "\u27E8expression\u27E9")
	} else {
		attr_type := setting_string(obj, "type")
		initial := setting_child(obj, "initial value")
		if initial == nil {
			mu.label(ctx, "(none)")
		} else {
			project_editable_initial_value(ctx, initial, attr_type)
		}
	}

	// Delete button
	if .SUBMIT in mu.button(ctx, "X") {
		delete_attribute(parent, obj)
		return true
	}

	return false
}

// Type selection dropdown
project_type_dropdown :: proc(ctx: ^mu.Context, obj: ^Ast_Object) {
	current := setting_string(obj, "type")
	label := current if len(current) > 0 else "(select type)"
	popup_name := fmt.tprintf("type_%s", obj.id)

	if .SUBMIT in mu.button(ctx, label, opt = {.ALIGN_CENTER}) {
		mu.open_popup(ctx, popup_name)
	}

	if mu.popup(ctx, popup_name) {
		mu.layout_row(ctx, {140}, 25)
		for t in ATTRIBUTE_TYPES {
			if .SUBMIT in mu.button(ctx, t, opt = {.ALIGN_CENTER}) {
				obj.settings["type"] = t
				mu.get_container(ctx, popup_name).open = false
			}
		}
	}
}

// Editable initial value projection — dispatches on concept and type
project_editable_initial_value :: proc(ctx: ^mu.Context, obj: ^Ast_Object, attr_type: string) {
	switch obj.concept {
	case .Number:
		switch attr_type {
		case "amount", "percentage":
			project_number_edit(ctx, obj, attr_type)
		case "boolean":
			project_bool_edit(ctx, obj, "value")
		case "date range":
			mu.label(ctx, "(date range)")
		case:
			mu.label(ctx, fmt.tprintf("%.4g", setting_f64(obj, "value")))
		}
	case .Attribute_Reference:
		ref := setting_reference(obj, "attribute")
		mu.label(ctx, fmt.tprintf("ref -> %s", ref.ref))
	case .Record_Type, .Data_Attribute,
	     .Binary_Expression, .Placeholder, .Business_Rule, .Increment_Effect:
		mu.label(ctx, fmt.tprintf("<%v>", obj.concept))
	}
}

// Numeric value editor using mu.slider (visible thumb + track)
project_number_edit :: proc(ctx: ^mu.Context, obj: ^Ast_Object, attr_type: string) {
	mu.push_id(ctx, obj.id)
	defer mu.pop_id(ctx)

	val_ptr := get_number_value(obj, "value")

	// Detect if AST stores int or f64
	raw_val, has_val := obj.settings["value"]
	is_int := false
	if has_val {
		_, is_int = raw_val.(int)
	}

	step: mu.Real = 1.0 if is_int else 0.01
	fmt_str := "%.0f" if is_int else "%.2f"

	// Range depends on type
	low: mu.Real = 0
	high: mu.Real = 100 if attr_type == "percentage" else 10000

	// Sync from AST when not focused
	id := mu.get_id(ctx, "value")
	if ctx.focus_id != id {
		sync_number_from_ast(val_ptr, obj, "value")
	}

	res := mu.slider(ctx, val_ptr, low, high, step, fmt_str)

	if .CHANGE in res {
		write_number_to_ast(obj, "value", val_ptr^, is_int)
	}
}

// Boolean checkbox editor
project_bool_edit :: proc(ctx: ^mu.Context, obj: ^Ast_Object, key: string) {
	mu.push_id(ctx, obj.id)
	defer mu.pop_id(ctx)

	ptr := get_bool_value(obj, key)

	// Sync from AST when not focused
	val, has := obj.settings[key]
	if has {
		if b, is_bool := val.(bool); is_bool {
			ptr^ = b
		}
	}

	res := mu.checkbox(ctx, "", ptr)

	if .CHANGE in res {
		obj.settings[key] = ptr^
	}
}
