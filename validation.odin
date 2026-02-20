package main

import "core:fmt"

Issue :: struct {
	message: string,
	object:  ^Ast_Object,
	setting: string,
}

current_issues: [dynamic]Issue

collect_all_issues :: proc(root: ^Ast_Object) -> [dynamic]Issue {
	issues := make([dynamic]Issue, context.temp_allocator)
	collect_issues_recursive(root, root, &issues)
	return issues
}

collect_issues_recursive :: proc(obj: ^Ast_Object, root: ^Ast_Object, issues: ^[dynamic]Issue) {
	if obj == nil do return

	switch obj.concept {
	case .Record_Type:
		check_record_type(obj, root, issues)
		// Recurse into attributes
		attrs := setting_children(obj, "attributes")
		for attr in attrs {
			collect_issues_recursive(attr, root, issues)
		}
		// Recurse into business rules
		rules := setting_children(obj, "rules")
		for rule in rules {
			collect_issues_recursive(rule, root, issues)
		}
	case .Data_Attribute:
		check_attribute(obj, root, issues)
		// Recurse into initial value child
		initial := setting_child(obj, "initial value")
		if initial != nil {
			collect_issues_recursive(initial, root, issues)
		}
	case .Attribute_Reference:
		check_reference(obj, root, issues)
	case .Binary_Expression:
		check_binary_expression(obj, root, issues)
		left := setting_child(obj, "left")
		right := setting_child(obj, "right")
		if left != nil do collect_issues_recursive(left, root, issues)
		if right != nil do collect_issues_recursive(right, root, issues)
	case .Business_Rule:
		check_business_rule(obj, root, issues)
		// Recurse into condition
		condition := setting_child(obj, "condition")
		if condition != nil do collect_issues_recursive(condition, root, issues)
		// Recurse into effects
		effects := setting_children(obj, "effects")
		for effect in effects {
			collect_issues_recursive(effect, root, issues)
		}
	case .Increment_Effect:
		check_increment_effect(obj, root, issues)
		// Recurse into value expression
		value_expr := setting_child(obj, "value")
		if value_expr != nil do collect_issues_recursive(value_expr, root, issues)
	case .Number, .Placeholder:
		// No validation rules for these
	}
}

// Check for duplicate attribute names within a record type
check_record_type :: proc(obj: ^Ast_Object, root: ^Ast_Object, issues: ^[dynamic]Issue) {
	attrs := setting_children(obj, "attributes")
	for j := 0; j < len(attrs); j += 1 {
		name_j := setting_string(attrs[j], "name")
		if len(name_j) == 0 do continue
		for i := 0; i < j; i += 1 {
			name_i := setting_string(attrs[i], "name")
			if name_i == name_j {
				append(issues, Issue{
					message = fmt.tprintf("Duplicate attribute name: \"%s\"", name_j),
					object  = attrs[j],
					setting = "name",
				})
				break
			}
		}
	}
}

// Check attribute: empty name, type mismatch on initial value
check_attribute :: proc(obj: ^Ast_Object, root: ^Ast_Object, issues: ^[dynamic]Issue) {
	// Empty name check
	name := setting_string(obj, "name")
	if len(name) == 0 {
		append(issues, Issue{
			message = "Attribute name must not be empty",
			object  = obj,
			setting = "name",
		})
	}

	// Type mismatch: Number initial value on boolean or date range attribute
	attr_type := setting_string(obj, "type")
	value_kind := setting_string(obj, "value_kind")
	if len(value_kind) == 0 do value_kind = "initial"

	if value_kind == "initial" {
		initial := setting_child(obj, "initial value")
		if initial != nil && initial.concept == .Number {
			if attr_type == "boolean" || attr_type == "date range" {
				append(issues, Issue{
					message = fmt.tprintf("Type mismatch: numeric value on %s attribute", attr_type),
					object  = obj,
					setting = "initial value",
				})
			}
		}
	}
}

// Check reference: unselected or dangling
check_reference :: proc(obj: ^Ast_Object, root: ^Ast_Object, issues: ^[dynamic]Issue) {
	ref := setting_reference(obj, "attribute")
	if len(ref.ref) == 0 {
		append(issues, Issue{
			message = "No attribute selected for reference",
			object  = obj,
			setting = "attribute",
		})
	} else {
		target := resolve_reference(ref, root)
		if target == nil {
			append(issues, Issue{
				message = fmt.tprintf("Dangling reference: target \"%s\" not found", ref.ref),
				object  = obj,
				setting = "attribute",
			})
		}
	}
}

// Check if there is any issue for a given object and setting
has_issue :: proc(obj: ^Ast_Object, setting: string) -> bool {
	for issue in current_issues {
		if issue.object == obj && issue.setting == setting {
			return true
		}
	}
	return false
}

// Check binary expression for type errors
check_binary_expression :: proc(obj: ^Ast_Object, root: ^Ast_Object, issues: ^[dynamic]Issue) {
	left := setting_child(obj, "left")
	right := setting_child(obj, "right")
	left_type := type_of(left, root)
	right_type := type_of(right, root)

	// Only report if both operands have known types but combination is invalid
	_, l_ok := left_type.(Builtin_Type)
	_, r_ok := right_type.(Builtin_Type)
	if !l_ok || !r_ok do return

	op := Operator(setting_int(obj, "operator"))
	result := result_type_for_operator(op, left_type, right_type)
	if result == nil {
		append(issues, Issue{
			message = fmt.tprintf(
				"Type error: %s %s %s is not valid",
				dsl_type_name(left_type),
				operator_symbol(op),
				dsl_type_name(right_type),
			),
			object  = obj,
			setting = "operator",
		})
	}
}

// Check business rule: condition must be Boolean type
check_business_rule :: proc(obj: ^Ast_Object, root: ^Ast_Object, issues: ^[dynamic]Issue) {
	condition := setting_child(obj, "condition")
	if condition != nil && condition.concept != .Placeholder {
		cond_type := type_of(condition, root)
		if cond_type != nil && !are_types_equal(cond_type, Builtin_Type.Boolean) {
			append(issues, Issue{
				message = fmt.tprintf("Condition must be Boolean, got %s", dsl_type_name(cond_type)),
				object  = obj,
				setting = "condition",
			})
		}
	}
}

// Check increment effect: attribute must be selected, value type must match
check_increment_effect :: proc(obj: ^Ast_Object, root: ^Ast_Object, issues: ^[dynamic]Issue) {
	ref := setting_reference(obj, "attribute")
	if len(ref.ref) == 0 {
		append(issues, Issue{
			message = "No attribute selected for effect",
			object  = obj,
			setting = "attribute",
		})
	} else {
		target := resolve_reference(ref, root)
		if target == nil {
			append(issues, Issue{
				message = fmt.tprintf("Dangling reference: target \"%s\" not found", ref.ref),
				object  = obj,
				setting = "attribute",
			})
		} else {
			// Check value type matches target attribute type
			value_expr := setting_child(obj, "value")
			if value_expr != nil && value_expr.concept != .Placeholder {
				val_type := type_of(value_expr, root)
				attr_type := attribute_type_to_dsl_type(setting_string(target, "type"))
				if val_type != nil && attr_type != nil && !are_types_equal(val_type, attr_type) {
					append(issues, Issue{
						message = fmt.tprintf(
							"Type mismatch: effect value is %s but attribute is %s",
							dsl_type_name(val_type),
							dsl_type_name(attr_type),
						),
						object  = obj,
						setting = "value",
					})
				}
			}
		}
	}
}

// Get all issues for a given object and setting
get_issues_for :: proc(obj: ^Ast_Object, setting: string) -> []Issue {
	result := make([dynamic]Issue, context.temp_allocator)
	for issue in current_issues {
		if issue.object == obj && issue.setting == setting {
			append(&result, issue)
		}
	}
	return result[:]
}
