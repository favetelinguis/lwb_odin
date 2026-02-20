package main

import "core:fmt"
import "core:os"
import "core:strings"

GENERATED_CODE_PATH :: "generated/generated.odin"

dsl_type_to_odin :: proc(type_str: string) -> string {
	switch type_str {
	case "amount":     return "f64"
	case "percentage": return "f64"
	case "boolean":    return "bool"
	case "date range": return "string"
	}
	return "string"
}

sanitize_name :: proc(name: string) -> string {
	if len(name) == 0 do return "unnamed"
	b := strings.builder_make(context.temp_allocator)
	for r in name {
		if r == ' ' {
			strings.write_byte(&b, '_')
		} else {
			strings.write_rune(&b, r)
		}
	}
	return strings.to_string(b)
}

generate_code :: proc(root: ^Ast_Object) -> string {
	b := strings.builder_make()
	strings.write_string(&b, "package generated\n\n")

	if root != nil && root.concept == .Record_Type {
		generate_record_type(&b, root)
		strings.write_byte(&b, '\n')
		generate_default_proc(&b, root)
		// Generate business rules if any exist
		rules := setting_children(root, "rules")
		if len(rules) > 0 {
			strings.write_byte(&b, '\n')
			generate_apply_rules(&b, root)
		}
	}

	return strings.to_string(b)
}

generate_record_type :: proc(b: ^strings.Builder, obj: ^Ast_Object) {
	name := setting_string(obj, "name")
	struct_name := sanitize_name(name)

	strings.write_string(b, struct_name)
	strings.write_string(b, " :: struct {\n")

	attrs := setting_children(obj, "attributes")
	for attr in attrs {
		attr_name := sanitize_name(setting_string(attr, "name"))
		attr_type := dsl_type_to_odin(setting_string(attr, "type"))

		strings.write_string(b, "\t")
		strings.write_string(b, attr_name)
		strings.write_string(b, ": ")
		strings.write_string(b, attr_type)
		strings.write_string(b, ",\n")
	}

	strings.write_string(b, "}\n")
}

generate_default_proc :: proc(b: ^strings.Builder, obj: ^Ast_Object) {
	name := setting_string(obj, "name")
	struct_name := sanitize_name(name)
	proc_name := fmt.tprintf("make_default_%s", strings.to_lower(struct_name, context.temp_allocator))

	strings.write_string(b, proc_name)
	strings.write_string(b, " :: proc() -> ")
	strings.write_string(b, struct_name)
	strings.write_string(b, " {\n")
	strings.write_string(b, "\treturn ")
	strings.write_string(b, struct_name)
	strings.write_string(b, "{\n")

	attrs := setting_children(obj, "attributes")
	for attr in attrs {
		value_kind := setting_string(attr, "value_kind")

		initial := setting_child(attr, "initial value")
		if initial == nil do continue

		attr_name := sanitize_name(setting_string(attr, "name"))

		if value_kind == "computed" {
			strings.write_string(b, "\t\t")
			strings.write_string(b, attr_name)
			strings.write_string(b, " = ")
			generate_expression(b, initial)
			strings.write_string(b, ",  // computed\n")
			continue
		}

		if value_kind == "reference" {
			if initial.concept == .Attribute_Reference {
				ref := setting_reference(initial, "attribute")
				target := resolve_reference(ref, rental_ast)
				if target != nil {
					target_name := sanitize_name(setting_string(target, "name"))
					// Look up the target's initial value
					target_initial := setting_child(target, "initial value")
					val_str: string
					if target_initial != nil && target_initial.concept == .Number {
						raw_val, has := target_initial.settings["value"]
						if has {
							switch v in raw_val {
							case int:
								val_str = fmt.tprintf("%d", v)
							case f64:
								val_str = fmt.tprintf("%g", v)
							case bool:
								val_str = "true" if v else "false"
							case string, ^Ast_Object, [dynamic]^Ast_Object, Ast_Reference:
								val_str = ""
							}
						}
					}
					// Fall back to zero value for the type
					if len(val_str) == 0 {
						attr_type := setting_string(attr, "type")
						switch attr_type {
						case "boolean":
							val_str = "false"
						case "date range":
							val_str = "\"\""
						case:
							val_str = "0"
						}
					}
					strings.write_string(b, "\t\t")
					strings.write_string(b, attr_name)
					strings.write_string(b, " = ")
					strings.write_string(b, val_str)
					strings.write_string(b, fmt.tprintf(",  // copies %s\n", target_name))
				}
			}
			continue
		}

		// Initial value — emit Number values
		if initial.concept == .Number {
			raw_val, has := initial.settings["value"]
			if !has do continue

			strings.write_string(b, "\t\t")
			strings.write_string(b, attr_name)
			strings.write_string(b, " = ")

			switch v in raw_val {
			case int:
				strings.write_string(b, fmt.tprintf("%d", v))
			case f64:
				strings.write_string(b, fmt.tprintf("%g", v))
			case bool:
				strings.write_string(b, "true" if v else "false")
			case string, ^Ast_Object, [dynamic]^Ast_Object, Ast_Reference:
				strings.write_string(b, "0")
			}

			strings.write_string(b, ",\n")
		}
	}

	strings.write_string(b, "\t}\n")
	strings.write_string(b, "}\n")
}

generate_apply_rules :: proc(b: ^strings.Builder, obj: ^Ast_Object) {
	name := setting_string(obj, "name")
	struct_name := sanitize_name(name)
	proc_name := fmt.tprintf("apply_rules_%s", strings.to_lower(struct_name, context.temp_allocator))

	strings.write_string(b, proc_name)
	strings.write_string(b, " :: proc(self: ^")
	strings.write_string(b, struct_name)
	strings.write_string(b, ") {\n")

	rules := setting_children(obj, "rules")
	for rule in rules {
		generate_business_rule(b, rule)
	}

	strings.write_string(b, "}\n")
}

generate_business_rule :: proc(b: ^strings.Builder, rule: ^Ast_Object) {
	condition := setting_child(rule, "condition")
	// Skip rules with incomplete conditions
	if condition == nil || condition.concept == .Placeholder {
		strings.write_string(b, "\t// rule skipped: incomplete condition\n")
		return
	}
	strings.write_string(b, "\tif ")
	generate_expression(b, condition)
	strings.write_string(b, " {\n")

	effects := setting_children(rule, "effects")
	for effect in effects {
		generate_increment_effect(b, effect)
	}

	strings.write_string(b, "\t}\n")
}

generate_increment_effect :: proc(b: ^strings.Builder, effect: ^Ast_Object) {
	ref := setting_reference(effect, "attribute")
	target := resolve_reference(ref, rental_ast)
	if target == nil {
		strings.write_string(b, "\t\t// effect skipped: unresolved attribute\n")
		return
	}
	value_expr := setting_child(effect, "value")
	if value_expr == nil || value_expr.concept == .Placeholder {
		strings.write_string(b, "\t\t// effect skipped: incomplete value\n")
		return
	}
	attr_name := sanitize_name(setting_string(target, "name"))

	strings.write_string(b, "\t\tself.")
	strings.write_string(b, attr_name)
	strings.write_string(b, " += ")
	generate_expression(b, value_expr)
	strings.write_string(b, "\n")
}

generate_expression :: proc(b: ^strings.Builder, expr: ^Ast_Object) {
	if expr == nil {
		strings.write_string(b, "0")
		return
	}

	switch expr.concept {
	case .Number:
		raw_val, has := expr.settings["value"]
		if !has {
			strings.write_string(b, "0")
			return
		}
		switch v in raw_val {
		case int:
			strings.write_string(b, fmt.tprintf("%d", v))
		case f64:
			strings.write_string(b, fmt.tprintf("%g", v))
		case bool, string, ^Ast_Object, [dynamic]^Ast_Object, Ast_Reference:
			strings.write_string(b, "0")
		}

	case .Attribute_Reference:
		ref := setting_reference(expr, "attribute")
		target := resolve_reference(ref, rental_ast)
		if target != nil {
			strings.write_string(b, "self.")
			strings.write_string(b, sanitize_name(setting_string(target, "name")))
		} else {
			strings.write_string(b, "0")
		}

	case .Binary_Expression:
		left := setting_child(expr, "left")
		right := setting_child(expr, "right")
		op := Operator(setting_int(expr, "operator"))
		strings.write_string(b, "(")
		generate_expression(b, left)
		strings.write_string(b, " ")
		strings.write_string(b, operator_symbol(op))
		strings.write_string(b, " ")
		generate_expression(b, right)
		strings.write_string(b, ")")

	case .Placeholder:
		strings.write_string(b, "0")

	case .Record_Type, .Data_Attribute, .Business_Rule, .Increment_Effect:
		strings.write_string(b, "0")
	}
}

save_generated_code :: proc(root: ^Ast_Object) {
	code := generate_code(root)
	os.make_directory("generated")
	ok := os.write_entire_file(GENERATED_CODE_PATH, transmute([]u8)code)
	if ok {
		fmt.println("Generated code written to", GENERATED_CODE_PATH)
	} else {
		fmt.println("Failed to write generated code to", GENERATED_CODE_PATH)
	}
}
