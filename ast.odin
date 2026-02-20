package main

import "core:fmt"
import "core:mem"
import "core:strconv"

Concept :: enum {
	Record_Type,
	Data_Attribute,
	Number,
	Attribute_Reference,
	Binary_Expression,
	Placeholder,
	// Future milestones:
	Business_Rule,
	Increment_Effect,
}

Operator :: enum {
	Add,
	Subtract,
	Multiply,
	Divide,
	Less_Than,
	Less_Equal,
	Equal,
	And,
	Or,
}

operator_symbol :: proc(op: Operator) -> string {
	switch op {
	case .Add:        return "+"
	case .Subtract:   return "-"
	case .Multiply:   return "*"
	case .Divide:     return "/"
	case .Less_Than:  return "<"
	case .Less_Equal: return "<="
	case .Equal:      return "=="
	case .And:        return "&&"
	case .Or:         return "||"
	}
	return "?"
}

operator_precedence :: proc(op: Operator) -> int {
	switch op {
	case .And, .Or:                return 0
	case .Less_Than, .Less_Equal, .Equal: return 1
	case .Add, .Subtract:          return 2
	case .Multiply, .Divide:       return 3
	}
	return 0
}

Builtin_Type :: enum {
	Amount,
	Percentage,
	Date_Range,
	Boolean,
}

// nil means "no type" / type error / unknown
DSL_Type :: union {
	Builtin_Type,
}

attribute_type_to_dsl_type :: proc(type_str: string) -> DSL_Type {
	switch type_str {
	case "amount":     return Builtin_Type.Amount
	case "percentage": return Builtin_Type.Percentage
	case "date range": return Builtin_Type.Date_Range
	case "boolean":    return Builtin_Type.Boolean
	}
	return nil
}

type_of :: proc(expr: ^Ast_Object, root: ^Ast_Object) -> DSL_Type {
	if expr == nil do return nil
	switch expr.concept {
	case .Number:
		return Builtin_Type.Amount
	case .Attribute_Reference:
		ref := setting_reference(expr, "attribute")
		target := resolve_reference(ref, root)
		if target == nil do return nil
		return attribute_type_to_dsl_type(setting_string(target, "type"))
	case .Binary_Expression:
		left := setting_child(expr, "left")
		right := setting_child(expr, "right")
		left_type := type_of(left, root)
		right_type := type_of(right, root)
		op := Operator(setting_int(expr, "operator"))
		return result_type_for_operator(op, left_type, right_type)
	case .Placeholder:
		return nil
	case .Record_Type, .Data_Attribute, .Business_Rule, .Increment_Effect:
		return nil
	}
	return nil
}

result_type_for_operator :: proc(op: Operator, left, right: DSL_Type) -> DSL_Type {
	l, l_ok := left.(Builtin_Type)
	r, r_ok := right.(Builtin_Type)
	if !l_ok || !r_ok do return nil

	switch op {
	case .Add, .Subtract:
		if l == .Amount && r == .Amount do return Builtin_Type.Amount
		if l == .Percentage && r == .Percentage do return Builtin_Type.Percentage
	case .Multiply:
		if l == .Amount && r == .Percentage do return Builtin_Type.Amount
		if l == .Percentage && r == .Amount do return Builtin_Type.Amount
	case .Divide:
		if l == .Amount && r == .Amount do return Builtin_Type.Percentage
	case .Less_Than, .Less_Equal, .Equal:
		if l == .Amount && r == .Amount do return Builtin_Type.Boolean
		if l == .Percentage && r == .Percentage do return Builtin_Type.Boolean
	case .And, .Or:
		if l == .Boolean && r == .Boolean do return Builtin_Type.Boolean
	}
	return nil
}

are_types_equal :: proc(a, b: DSL_Type) -> bool {
	a_bt, a_ok := a.(Builtin_Type)
	b_bt, b_ok := b.(Builtin_Type)
	if !a_ok || !b_ok do return false
	return a_bt == b_bt
}

dsl_type_name :: proc(t: DSL_Type) -> string {
	bt, ok := t.(Builtin_Type)
	if !ok do return "unknown"
	switch bt {
	case .Amount:     return "Amount"
	case .Percentage: return "Percentage"
	case .Date_Range: return "Date Range"
	case .Boolean:    return "Boolean"
	}
	return "unknown"
}

Ast_Reference :: struct {
	ref: string, // target object ID
}

Setting_Value :: union {
	string,
	bool,
	int,
	f64,
	^Ast_Object,
	[dynamic]^Ast_Object,
	Ast_Reference,
}

Ast_Object :: struct {
	id:       string,
	concept:  Concept,
	settings: map[string]Setting_Value,
}

next_id: int

make_ast_object :: proc(concept: Concept, allocator: mem.Allocator) -> ^Ast_Object {
	next_id += 1
	obj := new(Ast_Object, allocator)
	obj.id = fmt.aprintf("%d", next_id, allocator = allocator)
	obj.concept = concept
	obj.settings = make(map[string]Setting_Value, allocator = allocator)
	return obj
}

setting_string :: proc(obj: ^Ast_Object, key: string) -> string {
	val, ok := obj.settings[key]
	if !ok do return ""
	s, is_str := val.(string)
	if !is_str do return ""
	return s
}

setting_f64 :: proc(obj: ^Ast_Object, key: string) -> f64 {
	val, ok := obj.settings[key]
	if !ok do return 0
	v, is_f64 := val.(f64)
	if !is_f64 do return 0
	return v
}

setting_int :: proc(obj: ^Ast_Object, key: string) -> int {
	val, ok := obj.settings[key]
	if !ok do return 0
	v, is_int := val.(int)
	if !is_int do return 0
	return v
}

setting_child :: proc(obj: ^Ast_Object, key: string) -> ^Ast_Object {
	val, ok := obj.settings[key]
	if !ok do return nil
	child, is_child := val.(^Ast_Object)
	if !is_child do return nil
	return child
}

setting_children :: proc(obj: ^Ast_Object, key: string) -> [dynamic]^Ast_Object {
	val, ok := obj.settings[key]
	if !ok do return {}
	children, is_children := val.([dynamic]^Ast_Object)
	if !is_children do return {}
	return children
}

setting_reference :: proc(obj: ^Ast_Object, key: string) -> Ast_Reference {
	val, ok := obj.settings[key]
	if !ok do return {}
	ref, is_ref := val.(Ast_Reference)
	if !is_ref do return {}
	return ref
}

print_ast :: proc(obj: ^Ast_Object, indent: int = 0) {
	if obj == nil {
		print_indent(indent)
		fmt.println("<nil>")
		return
	}

	print_indent(indent)
	fmt.printf("%v (id=%s)\n", obj.concept, obj.id)

	for key, val in obj.settings {
		print_indent(indent + 1)
		switch v in val {
		case string:
			fmt.printf("%s: \"%s\"\n", key, v)
		case bool:
			fmt.printf("%s: %v\n", key, v)
		case int:
			fmt.printf("%s: %d\n", key, v)
		case f64:
			fmt.printf("%s: %f\n", key, v)
		case ^Ast_Object:
			fmt.printf("%s:\n", key)
			print_ast(v, indent + 2)
		case [dynamic]^Ast_Object:
			fmt.printf("%s: [%d children]\n", key, len(v))
			for child, i in v {
				print_indent(indent + 2)
				fmt.printf("[%d]\n", i)
				print_ast(child, indent + 3)
			}
		case Ast_Reference:
			fmt.printf("%s: ref -> \"%s\"\n", key, v.ref)
		}
	}
}

make_placeholder :: proc(allocator: mem.Allocator) -> ^Ast_Object {
	return make_ast_object(.Placeholder, allocator)
}

make_number_literal :: proc(value: f64, allocator: mem.Allocator) -> ^Ast_Object {
	obj := make_ast_object(.Number, allocator)
	obj.settings["value"] = value
	return obj
}

make_binary_expression :: proc(left: ^Ast_Object, right: ^Ast_Object, op: Operator, allocator: mem.Allocator) -> ^Ast_Object {
	obj := make_ast_object(.Binary_Expression, allocator)
	obj.settings["left"] = left
	obj.settings["right"] = right
	obj.settings["operator"] = int(op)
	return obj
}

delete_expression :: proc(parent_info: Parent_Info, allocator: mem.Allocator) {
	parent_info.object.settings[parent_info.setting_key] = make_placeholder(allocator)
}

side_transform :: proc(
	expr: ^Ast_Object,
	op: Operator,
	parent_info: Parent_Info,
	grandparent_info: Parent_Info,
	allocator: mem.Allocator,
) {
	placeholder := make_placeholder(allocator)
	// Check if we need to wrap the parent instead (lower/equal precedence on right child)
	if parent_info.object != nil &&
	   parent_info.object.concept == .Binary_Expression &&
	   parent_info.setting_key == "right" {
		parent_op := Operator(setting_int(parent_info.object, "operator"))
		if operator_precedence(op) <= operator_precedence(parent_op) {
			// Wrap the entire parent binary expression
			new_bin := make_binary_expression(parent_info.object, placeholder, op, allocator)
			grandparent_info.object.settings[grandparent_info.setting_key] = new_bin
			return
		}
	}
	// Default: wrap just this expression
	new_bin := make_binary_expression(expr, placeholder, op, allocator)
	parent_info.object.settings[parent_info.setting_key] = new_bin
}

make_business_rule :: proc(allocator: mem.Allocator) -> ^Ast_Object {
	obj := make_ast_object(.Business_Rule, allocator)
	obj.settings["condition"] = make_placeholder(allocator)
	obj.settings["effects"] = make([dynamic]^Ast_Object, allocator = allocator)
	return obj
}

make_increment_effect :: proc(allocator: mem.Allocator) -> ^Ast_Object {
	obj := make_ast_object(.Increment_Effect, allocator)
	obj.settings["attribute"] = Ast_Reference{}
	obj.settings["value"] = make_placeholder(allocator)
	return obj
}

add_business_rule :: proc(record: ^Ast_Object) {
	rule := make_business_rule(ast_allocator)
	val, ok := &record.settings["rules"]
	if ok {
		children := &val.([dynamic]^Ast_Object)
		append(children, rule)
	} else {
		rules := make([dynamic]^Ast_Object, allocator = ast_allocator)
		append(&rules, rule)
		record.settings["rules"] = rules
	}
}

delete_business_rule :: proc(record: ^Ast_Object, rule: ^Ast_Object) {
	val, ok := &record.settings["rules"]
	if !ok do return
	children := &val.([dynamic]^Ast_Object)
	for i := 0; i < len(children); i += 1 {
		if children[i] == rule {
			ordered_remove(children, i)
			return
		}
	}
}

add_effect :: proc(rule: ^Ast_Object) {
	effect := make_increment_effect(ast_allocator)
	val, ok := &rule.settings["effects"]
	if ok {
		children := &val.([dynamic]^Ast_Object)
		append(children, effect)
	}
}

delete_effect :: proc(rule: ^Ast_Object, effect: ^Ast_Object) {
	val, ok := &rule.settings["effects"]
	if !ok do return
	children := &val.([dynamic]^Ast_Object)
	for i := 0; i < len(children); i += 1 {
		if children[i] == effect {
			ordered_remove(children, i)
			return
		}
	}
}

build_rental_ast :: proc(allocator: mem.Allocator) -> ^Ast_Object {
	// Record Type: Rental
	rental := make_ast_object(.Record_Type, allocator)
	rental.settings["name"] = "Rental"

	// Attribute 0: rental period (date range)
	attr0 := make_ast_object(.Data_Attribute, allocator)
	attr0.settings["name"] = "rental period"
	attr0.settings["type"] = "date range"

	// Attribute 1: rental price before discount (amount), initial value = 0.0
	attr1 := make_ast_object(.Data_Attribute, allocator)
	attr1.settings["name"] = "rental price before discount"
	attr1.settings["type"] = "amount"
	initial_price := make_ast_object(.Number, allocator)
	initial_price.settings["value"] = f64(0.0)
	attr1.settings["initial value"] = initial_price

	// Attribute 2: discount (percentage), initial value = 0
	attr2 := make_ast_object(.Data_Attribute, allocator)
	attr2.settings["name"] = "discount"
	attr2.settings["type"] = "percentage"
	initial_discount := make_ast_object(.Number, allocator)
	initial_discount.settings["value"] = int(0)
	attr2.settings["initial value"] = initial_discount

	// Attribute 3: rental price after discount (amount), computed:
	// rental_price_before_discount * (1 - discount / 100)
	attr3 := make_ast_object(.Data_Attribute, allocator)
	attr3.settings["name"] = "rental price after discount"
	attr3.settings["type"] = "amount"
	attr3.settings["value_kind"] = "computed"

	ref_price := make_ast_object(.Attribute_Reference, allocator)
	ref_price.settings["attribute"] = Ast_Reference{ref = attr1.id}

	ref_discount := make_ast_object(.Attribute_Reference, allocator)
	ref_discount.settings["attribute"] = Ast_Reference{ref = attr2.id}

	// discount / 100
	div_expr := make_binary_expression(ref_discount, make_number_literal(100.0, allocator), .Divide, allocator)
	// 1 - discount / 100
	sub_expr := make_binary_expression(make_number_literal(1.0, allocator), div_expr, .Subtract, allocator)
	// rental_price_before_discount * (1 - discount / 100)
	full_expr := make_binary_expression(ref_price, sub_expr, .Multiply, allocator)

	attr3.settings["initial value"] = full_expr

	// Build children list
	attributes := make([dynamic]^Ast_Object, allocator = allocator)
	append(&attributes, attr0, attr1, attr2, attr3)
	rental.settings["attributes"] = attributes

	// Business Rule: When rental price before discount > 100 Then Increment discount by 5
	rule := make_business_rule(allocator)

	ref_price_cond := make_ast_object(.Attribute_Reference, allocator)
	ref_price_cond.settings["attribute"] = Ast_Reference{ref = attr1.id}
	condition := make_binary_expression(ref_price_cond, make_number_literal(100.0, allocator), .Less_Than, allocator)
	rule.settings["condition"] = condition

	effect := make_increment_effect(allocator)
	effect.settings["attribute"] = Ast_Reference{ref = attr2.id}
	effect.settings["value"] = make_number_literal(5.0, allocator)
	effects_val, _ := &rule.settings["effects"]
	effects_list := &effects_val.([dynamic]^Ast_Object)
	append(effects_list, effect)

	rules := make([dynamic]^Ast_Object, allocator = allocator)
	append(&rules, rule)
	rental.settings["rules"] = rules

	return rental
}

add_attribute :: proc(record: ^Ast_Object) -> ^Ast_Object {
	attr := make_ast_object(.Data_Attribute, ast_allocator)
	attr.settings["name"] = ""
	attr.settings["type"] = "amount"
	attr.settings["value_kind"] = "initial"

	// Default initial value: Number with value 0.0
	initial := make_ast_object(.Number, ast_allocator)
	initial.settings["value"] = f64(0.0)
	attr.settings["initial value"] = initial

	// Append to record's attributes array
	val, ok := &record.settings["attributes"]
	if ok {
		children := &val.([dynamic]^Ast_Object)
		append(children, attr)
	}
	return attr
}

delete_attribute :: proc(record: ^Ast_Object, attr: ^Ast_Object) {
	val, ok := &record.settings["attributes"]
	if !ok do return
	children := &val.([dynamic]^Ast_Object)
	for i := 0; i < len(children); i += 1 {
		if children[i] == attr {
			ordered_remove(children, i)
			return
		}
	}
}

resolve_reference :: proc(ref: Ast_Reference, root: ^Ast_Object) -> ^Ast_Object {
	if len(ref.ref) == 0 do return nil
	if root == nil do return nil
	if root.id == ref.ref do return root
	for _, val in root.settings {
		switch v in val {
		case ^Ast_Object:
			if found := resolve_reference(ref, v); found != nil do return found
		case [dynamic]^Ast_Object:
			for child in v {
				if found := resolve_reference(ref, child); found != nil do return found
			}
		case string, bool, int, f64, Ast_Reference:
		// skip non-object settings
		}
	}
	return nil
}

collect_attributes :: proc(record: ^Ast_Object) -> []^Ast_Object {
	children := setting_children(record, "attributes")
	return children[:]
}

find_max_id :: proc(obj: ^Ast_Object) -> int {
	if obj == nil do return 0
	max_val, _ := strconv.parse_int(obj.id)
	for _, val in obj.settings {
		switch v in val {
		case ^Ast_Object:
			child_max := find_max_id(v)
			if child_max > max_val do max_val = child_max
		case [dynamic]^Ast_Object:
			for child in v {
				child_max := find_max_id(child)
				if child_max > max_val do max_val = child_max
			}
		case string, bool, int, f64, Ast_Reference:
		}
	}
	return max_val
}

// --- private helpers ---

@(private = "file")
print_indent :: proc(level: int) {
	for _ in 0 ..< level {
		fmt.print("  ")
	}
}
