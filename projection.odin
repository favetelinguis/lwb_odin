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
	// Header row: keyword + name
	mu.layout_row(ctx, {120, -1}, 25)

	// Draw "Record Type" keyword in a distinct color
	old_text_color := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {100, 100, 220, 255} // blue-ish keyword color
	mu.label(ctx, "Record Type")
	ctx.style.colors[.TEXT] = old_text_color

	mu.label(ctx, setting_string(obj, "name"))

	// Table header
	mu.layout_row(ctx, {200, 120, -1}, 25)
	old_text2 := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {150, 150, 150, 255} // gray header
	mu.label(ctx, "Name")
	mu.label(ctx, "Type")
	mu.label(ctx, "Initial Value")
	ctx.style.colors[.TEXT] = old_text2

	// Attribute rows
	attrs := setting_children(obj, "attributes")
	for attr in attrs {
		project_attribute(ctx, attr)
	}
}

// Project a single attribute as a table row
project_attribute :: proc(ctx: ^mu.Context, obj: ^Ast_Object) {
	mu.layout_row(ctx, {200, 120, -1}, 25)
	mu.label(ctx, setting_string(obj, "name"))
	mu.label(ctx, setting_string(obj, "type"))

	// Initial value column
	initial := setting_child(obj, "initial value")
	if initial == nil {
		mu.label(ctx, "(none)")
	} else {
		project_initial_value(ctx, initial)
	}
}

// Project an initial value node (Number or Attribute Reference)
project_initial_value :: proc(ctx: ^mu.Context, obj: ^Ast_Object) {
	switch obj.concept {
	case .Number:
		// Try f64 first, then int
		val, ok := obj.settings["value"]
		if ok {
			switch v in val {
			case f64:
				mu.label(ctx, fmt.tprintf("%.4g", v))
			case int:
				mu.label(ctx, fmt.tprintf("%d", v))
			case string, bool, ^Ast_Object, [dynamic]^Ast_Object, Ast_Reference:
				mu.label(ctx, "?")
			}
		} else {
			mu.label(ctx, "0")
		}
	case .Attribute_Reference:
		ref := setting_reference(obj, "attribute")
		mu.label(ctx, fmt.tprintf("ref -> %s", ref.ref))
	case .Record_Type, .Data_Attribute,
	     .Binary_Expression, .Placeholder, .Business_Rule, .Increment_Effect:
		mu.label(ctx, fmt.tprintf("<%v>", obj.concept))
	}
}
