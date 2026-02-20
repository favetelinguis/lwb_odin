package main

import "core:fmt"
import "core:strconv"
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
	mu.layout_row(ctx, {180, 100, 90, 300, 25}, 25)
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

	// Business Rules section
	mu.layout_row(ctx, {-1}, 10)
	mu.label(ctx, "")
	mu.layout_row(ctx, {-1}, 25)
	old_section := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {100, 100, 220, 255}
	mu.label(ctx, "Business Rules")
	ctx.style.colors[.TEXT] = old_section

	rules_val, has_rules := &obj.settings["rules"]
	if has_rules {
		rules := &rules_val.([dynamic]^Ast_Object)
		i := 0
		for i < len(rules) {
			rule := rules[i]
			deleted := project_business_rule(ctx, rule, obj)
			if !deleted {
				i += 1
			}
		}
	}

	// Add Attribute + Add Rule + Save + Generate buttons
	mu.layout_row(ctx, {150, 150, 150, 150}, 25)
	if .SUBMIT in mu.button(ctx, "+ Add Attribute") {
		add_attribute(obj)
	}
	if .SUBMIT in mu.button(ctx, "+ Add Rule") {
		add_business_rule(obj)
	}
	if .SUBMIT in mu.button(ctx, "Save to File") {
		save_ast_to_file(rental_ast, AST_FILE_PATH)
	}
	if .SUBMIT in mu.button(ctx, "Generate Code") {
		save_generated_code(rental_ast)
	}
}

// Project a business rule. Returns true if deleted.
project_business_rule :: proc(ctx: ^mu.Context, rule: ^Ast_Object, record: ^Ast_Object) -> bool {
	mu.push_id(ctx, rule.id)
	defer mu.pop_id(ctx)

	// "When" keyword + condition expression
	mu.layout_row(ctx, {50, -1}, 25)
	old_text := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {100, 100, 220, 255}
	mu.label(ctx, "When")
	ctx.style.colors[.TEXT] = old_text

	condition := setting_child(rule, "condition")
	if condition != nil {
		project_expression(ctx, condition, Parent_Info{rule, "condition"}, Parent_Info{})
	}

	// "Then" keyword + effects + delete button
	mu.layout_row(ctx, {50, -1}, 25)
	old_text2 := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {100, 100, 220, 255}
	mu.label(ctx, "Then")
	ctx.style.colors[.TEXT] = old_text2

	effects_val, has_effects := &rule.settings["effects"]
	if has_effects {
		effects := &effects_val.([dynamic]^Ast_Object)
		i := 0
		for i < len(effects) {
			effect := effects[i]
			deleted := project_increment_effect(ctx, effect, rule, record)
			if !deleted {
				i += 1
			}
		}
	}

	// Add effect + delete rule buttons
	mu.layout_row(ctx, {100, 25}, 25)
	if .SUBMIT in mu.button(ctx, "+ effect") {
		add_effect(rule)
	}
	if .SUBMIT in mu.button(ctx, "X") {
		delete_business_rule(record, rule)
		return true
	}

	// Inline validation errors
	old_err := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {220, 60, 60, 255}
	for issue in get_issues_for(rule, "condition") {
		mu.layout_row(ctx, {-1}, 18)
		mu.label(ctx, issue.message)
	}
	ctx.style.colors[.TEXT] = old_err

	// Separator
	mu.layout_row(ctx, {-1}, 5)
	mu.label(ctx, "")

	return false
}

// Project an increment effect. Returns true if deleted.
project_increment_effect :: proc(ctx: ^mu.Context, effect: ^Ast_Object, rule: ^Ast_Object, record: ^Ast_Object) -> bool {
	mu.push_id(ctx, effect.id)
	defer mu.pop_id(ctx)

	mu.layout_row(ctx, {80, 150, 30, 200, 25}, 25)

	// "Increment" keyword
	old_text := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {100, 100, 220, 255}
	mu.label(ctx, "Increment")
	ctx.style.colors[.TEXT] = old_text

	// Attribute reference dropdown
	ref := setting_reference(effect, "attribute")
	popup_name := fmt.tprintf("eff_ref_%s", effect.id)

	label: string
	if len(ref.ref) == 0 {
		label = "(select attr)"
	} else {
		target := resolve_reference(ref, rental_ast)
		if target != nil {
			name := setting_string(target, "name")
			label = name if len(name) > 0 else "(unnamed)"
		} else {
			label = fmt.tprintf("(dangling: %s)", ref.ref)
		}
	}
	if .SUBMIT in mu.button(ctx, label, opt = {.ALIGN_CENTER}) {
		mu.open_popup(ctx, popup_name)
	}
	if mu.popup(ctx, popup_name) {
		mu.layout_row(ctx, {180}, 25)
		attrs := collect_attributes(record)
		for attr in attrs {
			name := setting_string(attr, "name")
			display := name if len(name) > 0 else "(unnamed)"
			if .SUBMIT in mu.button(ctx, display, opt = {.ALIGN_CENTER}) {
				effect.settings["attribute"] = Ast_Reference{ref = attr.id}
				mu.get_container(ctx, popup_name).open = false
			}
		}
	}

	// "by" keyword
	old_text2 := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {100, 100, 220, 255}
	mu.label(ctx, "by")
	ctx.style.colors[.TEXT] = old_text2

	// Value expression
	value_expr := setting_child(effect, "value")
	if value_expr != nil {
		project_expression(ctx, value_expr, Parent_Info{effect, "value"}, Parent_Info{})
	}

	// Delete effect button
	if .SUBMIT in mu.button(ctx, "x") {
		delete_effect(rule, effect)
		return true
	}

	// Inline validation errors
	old_err := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {220, 60, 60, 255}
	for issue in get_issues_for(effect, "attribute") {
		mu.layout_row(ctx, {-1}, 18)
		mu.label(ctx, issue.message)
	}
	for issue in get_issues_for(effect, "value") {
		mu.layout_row(ctx, {-1}, 18)
		mu.label(ctx, issue.message)
	}
	ctx.style.colors[.TEXT] = old_err

	return false
}

// Project a single attribute as a table row. Returns true if the attribute was deleted.
project_attribute :: proc(ctx: ^mu.Context, obj: ^Ast_Object, parent: ^Ast_Object) -> bool {
	mu.push_id(ctx, obj.id)
	defer mu.pop_id(ctx)

	mu.layout_row(ctx, {180, 100, 90, 300, 25}, 25)

	// Editable name — red background if there's an issue
	name_has_issue := has_issue(obj, "name")
	if name_has_issue {
		ctx.style.colors[.BASE] = {80, 20, 20, 255}
	}
	ast_textbox(ctx, obj, "name")
	if name_has_issue {
		ctx.style.colors[.BASE] = mu.default_style.colors[.BASE]
	}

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
		for k in ([3]string{"initial", "computed", "reference"}) {
			if .SUBMIT in mu.button(ctx, k, opt = {.ALIGN_CENTER}) {
				old_kind := setting_string(obj, "value_kind")
				obj.settings["value_kind"] = k
				// When switching kinds, replace the initial value object
				if k == "computed" && old_kind != "computed" {
					obj.settings["initial value"] = make_placeholder(ast_allocator)
				} else if k == "reference" && old_kind != "reference" {
					ref_obj := make_ast_object(.Attribute_Reference, ast_allocator)
					ref_obj.settings["attribute"] = Ast_Reference{}
					obj.settings["initial value"] = ref_obj
				} else if k == "initial" && old_kind != "initial" {
					num_obj := make_ast_object(.Number, ast_allocator)
					num_obj.settings["value"] = f64(0.0)
					obj.settings["initial value"] = num_obj
				}
				mu.get_container(ctx, kind_popup).open = false
			}
		}
	}

	// Initial value / computed expression / reference column
	if value_kind == "computed" {
		initial := setting_child(obj, "initial value")
		if initial != nil {
			project_expression(ctx, initial, Parent_Info{obj, "initial value"}, Parent_Info{})
			// Show inferred type annotation
			inferred := type_of(initial, rental_ast)
			old_type_text := ctx.style.colors[.TEXT]
			if inferred == nil {
				ctx.style.colors[.TEXT] = {220, 60, 60, 255}
				mu.label(ctx, ": type error")
			} else {
				ctx.style.colors[.TEXT] = {140, 140, 140, 255}
				mu.label(ctx, fmt.tprintf(": %s", dsl_type_name(inferred)))
			}
			ctx.style.colors[.TEXT] = old_type_text
		} else {
			mu.label(ctx, "\u27E8expression\u27E9")
		}
	} else {
		attr_type := setting_string(obj, "type")
		initial := setting_child(obj, "initial value")
		if initial == nil {
			mu.label(ctx, "(none)")
		} else {
			project_editable_initial_value(ctx, initial, attr_type, parent)
		}
	}

	// Delete button
	if .SUBMIT in mu.button(ctx, "X") {
		delete_attribute(parent, obj)
		return true
	}

	// Inline error labels
	old_err_text := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {220, 60, 60, 255}
	for issue in get_issues_for(obj, "name") {
		mu.layout_row(ctx, {-1}, 18)
		mu.label(ctx, issue.message)
	}
	for issue in get_issues_for(obj, "initial value") {
		mu.layout_row(ctx, {-1}, 18)
		mu.label(ctx, issue.message)
	}
	ctx.style.colors[.TEXT] = old_err_text

	// Show errors from child reference object if present
	initial := setting_child(obj, "initial value")
	if initial != nil && initial.concept == .Attribute_Reference {
		ctx.style.colors[.TEXT] = {220, 60, 60, 255}
		for issue in get_issues_for(initial, "attribute") {
			mu.layout_row(ctx, {-1}, 18)
			mu.label(ctx, issue.message)
		}
		ctx.style.colors[.TEXT] = old_err_text
	}

	return false
}

// Recursive expression projection (interactive)
project_expression :: proc(ctx: ^mu.Context, expr: ^Ast_Object, parent_info: Parent_Info, grandparent_info: Parent_Info) {
	if expr == nil {
		mu.label(ctx, "<nil>")
		return
	}

	mu.push_id(ctx, expr.id)
	defer mu.pop_id(ctx)

	switch expr.concept {
	case .Placeholder:
		project_placeholder_button(ctx, expr, parent_info)

	case .Number:
		project_expr_number_edit(ctx, expr)
		project_expr_delete_button(ctx, parent_info)
		project_side_transform_button(ctx, expr, parent_info, grandparent_info)

	case .Attribute_Reference:
		project_expr_attr_ref(ctx, expr)
		project_expr_delete_button(ctx, parent_info)
		project_side_transform_button(ctx, expr, parent_info, grandparent_info)

	case .Binary_Expression:
		left := setting_child(expr, "left")
		right := setting_child(expr, "right")
		op := Operator(setting_int(expr, "operator"))

		left_parent := Parent_Info{expr, "left"}
		right_parent := Parent_Info{expr, "right"}

		// Highlight operator in red if there's a type error
		op_has_issue := has_issue(expr, "operator")

		project_expr_child(ctx, left, op, left_parent, parent_info)
		old_text := ctx.style.colors[.TEXT]
		ctx.style.colors[.TEXT] = {220, 60, 60, 255} if op_has_issue else {200, 200, 100, 255}
		mu.label(ctx, operator_symbol(op))
		ctx.style.colors[.TEXT] = old_text
		project_expr_child(ctx, right, op, right_parent, parent_info)

		project_expr_delete_button(ctx, parent_info)

	case .Record_Type, .Data_Attribute, .Business_Rule, .Increment_Effect:
		mu.label(ctx, fmt.tprintf("<%v>", expr.concept))
	}
}

// Project an expression child, adding parentheses if needed for precedence
project_expr_child :: proc(ctx: ^mu.Context, child: ^Ast_Object, parent_op: Operator, parent_info: Parent_Info, grandparent_info: Parent_Info) {
	if child == nil {
		mu.label(ctx, "<nil>")
		return
	}
	needs_parens := false
	if child.concept == .Binary_Expression {
		child_op := Operator(setting_int(child, "operator"))
		if operator_precedence(child_op) < operator_precedence(parent_op) {
			needs_parens = true
		}
	}
	if needs_parens {
		mu.label(ctx, "(")
		project_expression(ctx, child, parent_info, grandparent_info)
		mu.label(ctx, ")")
	} else {
		project_expression(ctx, child, parent_info, grandparent_info)
	}
}

// Clickable placeholder — opens popup to insert Number or Attribute_Reference
project_placeholder_button :: proc(ctx: ^mu.Context, expr: ^Ast_Object, parent_info: Parent_Info) {
	popup_name := fmt.tprintf("ph_%s", expr.id)
	old_text := ctx.style.colors[.TEXT]
	ctx.style.colors[.TEXT] = {140, 140, 140, 255}
	if .SUBMIT in mu.button(ctx, "\u27E8expr\u27E9", opt = {.ALIGN_CENTER}) {
		mu.open_popup(ctx, popup_name)
	}
	ctx.style.colors[.TEXT] = old_text

	if mu.popup(ctx, popup_name) {
		mu.layout_row(ctx, {160}, 25)
		// Option: insert a number literal
		if .SUBMIT in mu.button(ctx, "Number (0)", opt = {.ALIGN_CENTER}) {
			parent_info.object.settings[parent_info.setting_key] = make_number_literal(0.0, ast_allocator)
			mu.get_container(ctx, popup_name).open = false
		}
		// Options: insert attribute references
		attrs := collect_attributes(rental_ast)
		for attr in attrs {
			name := setting_string(attr, "name")
			display := name if len(name) > 0 else "(unnamed)"
			if .SUBMIT in mu.button(ctx, fmt.tprintf("@ %s", display), opt = {.ALIGN_CENTER}) {
				ref_obj := make_ast_object(.Attribute_Reference, ast_allocator)
				ref_obj.settings["attribute"] = Ast_Reference{ref = attr.id}
				parent_info.object.settings[parent_info.setting_key] = ref_obj
				mu.get_container(ctx, popup_name).open = false
			}
		}
	}
}

// Editable number in expression context — inline textbox
project_expr_number_edit :: proc(ctx: ^mu.Context, expr: ^Ast_Object) {
	buf := get_text_buffer(expr, "value")

	id := mu.get_id(ctx, "num_edit")

	// Sync from AST when not focused
	if ctx.focus_id != id {
		val := setting_f64(expr, "value")
		sync_text_from_ast(buf, fmt.tprintf("%g", val))
	}

	r := mu.layout_next(ctx)
	res := mu.textbox_raw(ctx, buf.buf[:], &buf.len, id, r)

	if .SUBMIT in res || .CHANGE in res {
		text := string(buf.buf[:buf.len])
		if parsed, ok := strconv.parse_f64(text); ok {
			expr.settings["value"] = parsed
		}
	}
}

// Attribute reference display in expression context
project_expr_attr_ref :: proc(ctx: ^mu.Context, expr: ^Ast_Object) {
	ref := setting_reference(expr, "attribute")
	if len(ref.ref) == 0 {
		mu.label(ctx, "(no ref)")
	} else {
		target := resolve_reference(ref, rental_ast)
		if target != nil {
			name := setting_string(target, "name")
			old_text := ctx.style.colors[.TEXT]
			ctx.style.colors[.TEXT] = {80, 180, 80, 255}
			mu.label(ctx, name if len(name) > 0 else "(unnamed)")
			ctx.style.colors[.TEXT] = old_text
		} else {
			mu.label(ctx, fmt.tprintf("(dangling: %s)", ref.ref))
		}
	}
}

// Small "x" delete button next to expression nodes
project_expr_delete_button :: proc(ctx: ^mu.Context, parent_info: Parent_Info) {
	if parent_info.object == nil do return
	if .SUBMIT in mu.button(ctx, "x") {
		delete_expression(parent_info, ast_allocator)
	}
}

// Side transform button — opens popup to choose operator
project_side_transform_button :: proc(ctx: ^mu.Context, expr: ^Ast_Object, parent_info: Parent_Info, grandparent_info: Parent_Info) {
	if parent_info.object == nil do return
	popup_name := fmt.tprintf("st_%s", expr.id)
	if .SUBMIT in mu.button(ctx, "op") {
		mu.open_popup(ctx, popup_name)
	}
	if mu.popup(ctx, popup_name) {
		mu.layout_row(ctx, {80}, 25)
		for op in Operator {
			if .SUBMIT in mu.button(ctx, operator_symbol(op), opt = {.ALIGN_CENTER}) {
				side_transform(expr, op, parent_info, grandparent_info, ast_allocator)
				mu.get_container(ctx, popup_name).open = false
			}
		}
	}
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
project_editable_initial_value :: proc(ctx: ^mu.Context, obj: ^Ast_Object, attr_type: string, parent: ^Ast_Object) {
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
		project_reference_dropdown(ctx, obj, parent, attr_type)
	case .Record_Type, .Data_Attribute,
	     .Binary_Expression, .Placeholder, .Business_Rule, .Increment_Effect:
		mu.label(ctx, fmt.tprintf("<%v>", obj.concept))
	}
}

// Reference dropdown — select a sibling attribute as reference target
project_reference_dropdown :: proc(ctx: ^mu.Context, ref_obj: ^Ast_Object, parent: ^Ast_Object, attr_type: string) {
	mu.push_id(ctx, ref_obj.id)
	defer mu.pop_id(ctx)

	ref := setting_reference(ref_obj, "attribute")
	popup_name := fmt.tprintf("ref_%s", ref_obj.id)

	// Determine button label
	label: string
	if len(ref.ref) == 0 {
		label = "(select attribute)"
	} else {
		target := resolve_reference(ref, rental_ast)
		if target != nil {
			name := setting_string(target, "name")
			label = name if len(name) > 0 else "(unnamed)"
		} else {
			label = fmt.tprintf("(dangling: %s)", ref.ref)
		}
	}

	// Draw button — use warning color for dangling refs
	is_dangling := len(ref.ref) > 0 && resolve_reference(ref, rental_ast) == nil
	if is_dangling {
		old_text := ctx.style.colors[.TEXT]
		ctx.style.colors[.TEXT] = {220, 80, 80, 255}
		if .SUBMIT in mu.button(ctx, label, opt = {.ALIGN_CENTER}) {
			mu.open_popup(ctx, popup_name)
		}
		ctx.style.colors[.TEXT] = old_text
	} else {
		if .SUBMIT in mu.button(ctx, label, opt = {.ALIGN_CENTER}) {
			mu.open_popup(ctx, popup_name)
		}
	}

	// Popup with sibling attributes (excluding the attribute that owns this ref)
	if mu.popup(ctx, popup_name) {
		mu.layout_row(ctx, {180}, 25)
		attrs := collect_attributes(parent)
		for attr in attrs {
			// Skip self and attributes with a different type
			attr_initial := setting_child(attr, "initial value")
			if attr_initial == ref_obj do continue
			if setting_string(attr, "type") != attr_type do continue

			name := setting_string(attr, "name")
			display := name if len(name) > 0 else "(unnamed)"
			if .SUBMIT in mu.button(ctx, display, opt = {.ALIGN_CENTER}) {
				ref_obj.settings["attribute"] = Ast_Reference{ref = attr.id}
				mu.get_container(ctx, popup_name).open = false
			}
		}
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
