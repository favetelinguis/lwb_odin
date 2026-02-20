# LWB Odin — Incremental Implementation Plan

Each milestone builds on the previous. No milestone should be started before the prior one is working.

---

## Milestone 1: AST Core Data Structures (Book Ch 2–3, p.27–73)

**Goal**: Define the core AST types and factory procedure.

**Struct sketches**:
```odin
Concept :: enum {
    Record_Type,
    Attribute,
    Data_Type,
    Initial_Value,
    Attribute_Reference,
    Binary_Expression,
    Number_Literal,
    Placeholder,
    Business_Rule,
    Increment_Effect,
}

Attribute_Kind :: enum {
    Boolean,
    Currency,
    Percentage,
    Date_Range,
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

Ast_Reference :: struct {
    ref: string, // target object ID
}

Ast_Object :: struct {
    id:       string,
    concept:  Concept,
    settings: map[string]Setting_Value,
}
```

**Tasks**:
- Define all enums for concepts, attribute types
- Define `Ast_Object`, `Setting_Value`, `Ast_Reference` structs
- Implement `make_ast_object(concept, allocator) -> ^Ast_Object` with auto-generated ID
- Implement helpers: `setting_string(obj, key) -> string`, `setting_children(obj, key) -> [dynamic]^Ast_Object`
- Create a hardcoded initial AST representing the "Rental" record type with a few attributes (as in book Listing 3.5)
- Verify by printing AST to console

**Book reference**: Listings 2.1–2.4, 3.1–3.5

---

## Milestone 2: Basic Projection (Book Ch 4, p.74–95)

**Goal**: Render the AST visually using microui (read-only).

**Key procedures**:
```odin
project_ast :: proc(ctx: ^mu.Context, obj: ^Ast_Object)
project_record_type :: proc(ctx: ^mu.Context, obj: ^Ast_Object)
project_attribute :: proc(ctx: ^mu.Context, obj: ^Ast_Object)
project_data_type :: proc(ctx: ^mu.Context, obj: ^Ast_Object)
```

**Tasks**:
- Implement `project_ast` dispatcher that switches on `obj.concept`
- `project_record_type`: Display "Record Type" keyword, name, table header, iterate attributes
- `project_attribute`: Row with name, type, initial value column
- `project_data_type`: Display type name as styled text
- Use `mu.layout_row` for table-like grid layout
- Style keywords differently (use microui color overrides)
- Integrate into main loop (replace demo window with AST projection)

**Book reference**: Listings 4.1–4.6, Figure 4.1

---

## Milestone 3: Value Editing (Book Ch 5, p.96–124)

**Goal**: Make projected values editable.

**Key data**:
```odin
Editor_State :: struct {
    focused_object:  ^Ast_Object,
    focused_setting: string,
}
```

**Tasks**:
- Text input widget for attribute names (`mu.textbox` writing to AST setting)
- Dropdown widget for attribute type selection (`mu.combo` or custom popup)
- Number input for numeric initial values
- Checkbox for boolean initial values
- Wire all edits back to AST settings map
- Track focus/selection state for cursor management
- Show appropriate widget based on attribute type for "initial value" field

**Book reference**: Listings 5.1–5.9, Section 5.4

---

## Milestone 4: Add & Delete Objects (Book Ch 6, p.125–163)

**Goal**: Structural editing — add/remove attributes, introduce references.

**Tasks**:
- "Add Attribute" button below attribute table
- On click: create new `Ast_Object` with concept=Attribute, append to record type's "attributes" setting
- Delete button per attribute row
- On delete: remove from parent's children array, free memory
- "Value kind" selector: initial value vs. computed value
- When computed: show expression placeholder (full expression editing in later milestones)
- Maintain consistent AST state after structural edits

**Book reference**: Sections 6.1–6.3, Listings 6.1–6.8

---

## Milestone 5: Cross-References (Book Ch 6 continued, p.140–163)

**Goal**: Support references between AST nodes.

**Key additions**:
```odin
resolve_reference :: proc(ref: Ast_Reference, root: ^Ast_Object) -> ^Ast_Object
```

**Tasks**:
- Implement `Ast_Reference` resolution: search AST tree for object with matching ID
- Dropdown widget listing valid reference targets (other attributes in same record type)
- Display referenced attribute name in projection
- Constraint: referenced attribute must exist (dangling reference check)

**Book reference**: Sections 6.4–6.6, Listings 6.9–6.14

---

## Milestone 6: Persistence — Serialization (Book Ch 7, p.164–197)

**Goal**: Save/load AST to/from JSON files.

**Key procedures**:
```odin
serialize_ast :: proc(root: ^Ast_Object, allocator: mem.Allocator) -> []u8
deserialize_ast :: proc(data: []u8, allocator: mem.Allocator) -> ^Ast_Object
```

**Tasks**:
- Serialize AST to JSON: walk tree, convert settings to JSON-compatible format
- Handle references: serialize as `{"ref": "target-id"}`
- Deserialize: two-pass (1: build objects with IDs, 2: resolve references)
- File save/load via `core:os`
- Save button in UI, auto-load from file on startup if file exists

**Book reference**: Listings 7.1–7.6, Section 7.3

---

## Milestone 7: Constraints & Validation (Book Ch 9, p.233–270)

**Goal**: Validate AST content and display errors inline.

**Key types**:
```odin
Issue :: struct {
    message: string,
    object:  ^Ast_Object,
    setting: string,
}

issues_for :: proc(obj: ^Ast_Object, all_objects: []^Ast_Object) -> [dynamic]Issue
```

**Tasks**:
- Constraint: attribute name must be non-empty
- Constraint: attribute names must be unique within record type
- Constraint: initial value type must match attribute type
- Constraint: references must resolve to existing targets
- Collect issues by traversing AST recursively
- Display issues inline: red border on invalid fields, error label with message
- Display issue summary panel

**Book reference**: Listings 9.1–9.6, Section 9.2–9.4

---

## Milestone 8: Code Generation (Book Ch 8, p.198–232)

**Goal**: Generate Odin code from DSL content.

**Key procedures**:
```odin
generate_code :: proc(root: ^Ast_Object, builder: ^strings.Builder)
generate_record_type :: proc(obj: ^Ast_Object, builder: ^strings.Builder)
generate_attribute :: proc(obj: ^Ast_Object, builder: ^strings.Builder)
```

**Tasks**:
- Walk AST and emit Odin struct definitions for record types
- Attributes become struct fields with appropriate Odin types
- Initial values become default assignments
- Computed values generate getter-like expressions
- Output generated code to file or panel in UI
- "Generate" button in editor UI

**Book reference**: Listings 8.1–8.8, Section 8.2–8.3

---

## Milestone 9: Expressions Part 1 — Tree & Projection (Book Ch 11, p.290–315)

**Goal**: Binary expression trees with recursive projection.

**Struct sketches**:
```odin
Operator :: enum {
    Add,        // +
    Subtract,   // -
    Multiply,   // *
    Divide,     // /
    And,        // &&
    Or,         // ||
    Less_Than,  // <
    Less_Equal, // <=
    Equal,      // ==
}

operator_precedence :: proc(op: Operator) -> int
operator_symbol :: proc(op: Operator) -> string
```

**Tasks**:
- Binary Expression concept: left (`^Ast_Object`), operator (`Operator`), right (`^Ast_Object`)
- Number Literal concept: value (`f64`)
- Attribute Reference in expressions
- Placeholder concept for empty expression slots
- Recursive `project_expression` that handles all expression types
- Display expressions inline in attribute "computed as" column

**Book reference**: Listings 11.1–11.7, Section 11.2–11.4

---

## Milestone 10: Expressions Part 2 — Side Transforms & Precedence (Book Ch 12, p.316–343)

**Goal**: Build and restructure expression trees via editing, with correct precedence.

**Tasks**:
- Parenthesization logic based on operator precedence comparison
- Side transform: typing an operator after an expression wraps it as left operand of new binary expression
- Precedence-aware restructuring: when new operator has higher precedence, steal right operand from parent
- Delete within expression: replace subtree with placeholder
- Navigate between expression parts with keyboard

**Book reference**: Listings 12.1–12.6, Figures 12.1–12.2, Section 12.3

---

## Milestone 11: Type System (Book Ch 13, p.344–367)

**Goal**: Type inference and type checking for expressions.

**Struct sketches**:
```odin
DSL_Type :: union {
    Builtin_Type,
    No_Type,       // type error / unknown
}

Builtin_Type :: enum {
    Amount,
    Percentage,
    Date_Range,
    Boolean,
}

type_of :: proc(expr: ^Ast_Object, context: ^Ast_Object) -> DSL_Type
are_types_equal :: proc(a, b: DSL_Type) -> bool
```

**Tasks**:
- Define `DSL_Type` union and `Builtin_Type` enum
- `type_of` for number literals: returns Amount (default)
- `type_of` for attribute references: returns attribute's declared type
- `type_of` for binary expressions: apply operator type rules
- Operator type rules: amount+amount=amount, amount×percentage=amount, percentage+percentage=percentage, etc.
- Type error constraints: operand types must be compatible with operator
- Integrate type errors into constraint/issue system from Milestone 7
- Display inferred types in expression projection (optional, for debugging)

**Book reference**: Listings 13.1–13.5, Table 13.1, Section 13.2–13.3

---

## Milestone 12: Business Rules (Book Ch 14, p.368–398)

**Goal**: "When condition Then consequence" business rules.

**Struct sketches**:
```odin
// New concepts (already in Concept enum):
//   Business_Rule:     condition (^Ast_Object expr), consequence (^Ast_Object effect)
//   Increment_Effect:  attribute_ref (Ast_Reference), value (^Ast_Object expr)

generate_business_rule :: proc(rule: ^Ast_Object, builder: ^strings.Builder)
```

**Tasks**:
- Business Rule concept: "When" + boolean expression + "Then" + effect
- Increment Effect concept: "Increment" + attribute ref + "by" + expression
- Projection: tabular layout "When [condition] Then [effect]"
- Add business rules to record type (new "rules" setting)
- New comparison/logical operators: <, <=, ==, &&, ||
- Type checking: condition must be Boolean type, increment value must match attribute type
- Code generation: extend Milestone 8 to generate conditional logic for rules
- Output generated code to file

**Book reference**: Listings 14.1–14.8, Section 14.2–14.3

---

## Milestone 13: Polish & Integration

**Goal**: Final integration, UI polish, and completeness.

**Tasks**:
- Custom font rendering (JetBrains Mono — already in assets/)
- Consistent color scheme for DSL keywords, values, errors
- Multiple record types support
- File browser for save/load
- Migration support: version stamps on saved files, migration procs for schema changes (Ch 10)
- Help/about panel
- Final end-to-end testing with complete car rental DSL example from the book

**Book reference**: Ch 10 (p.271–289) for migration concepts, Ch 15 (p.399–420) for broader context
