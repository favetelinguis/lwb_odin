# LWB Odin — Projectional Editor

## Project Overview

- **Tech stack**: Odin, raylib (graphics/input), microui (immediate-mode UI)
- **Goal**: Projectional editor for a car rental DSL — edit AST directly, project visually
- **Book reference**: *Building User-Friendly DSLs* by Meinte Boersma (Manning, 2023)
- **Existing scaffold**: `main.odin` — working raylib + microui window with input handling and rendering

## Book Chapter Summaries

### Ch 1 — What is a Domain-Specific Language? (p.1–26)

Introduces DSLs: small languages tailored to a specific domain. Distinguishes **internal DSLs** (embedded in a host language) from **external DSLs** (standalone syntax). Key concepts: **domain model** (the concepts and their relationships), **notation** (how DSL content is presented), **runtime behavior** (what the DSL content does). Introduces **projectional editing** — the user edits the AST directly through a visual projection rather than editing text that gets parsed. The book builds a projectional editor for a car rental domain.

### Ch 2 — Representing DSL Content as Structured Data (p.27–42)

Defines the core AST structure: each node is an **AST object** with `concept` (type string), `id` (UUID string), and `settings` (key-value map). Settings values can be primitives (string, number, boolean) or child AST nodes (single or multi-valued). The car rental domain has: **Record Type** (with name and attributes), **Attribute** (with name, type, optional initial value), and **Data Type** (boolean, currency, percentage, date range). Introduces `Attribute Reference` for computed values. The AST forms a tree through parent-child relationships in settings.

### Ch 3 — Working with ASTs in Code (p.43–73)

Implements AST manipulation in JavaScript. Factory function `newAstObject(concept, id?, settings?)`. Multi-valued settings hold arrays of child AST objects. Helper functions: `isAstObject(value)`, `isAstReference(value)`. Serialization to JSON — AST objects serialize as `{concept, id, settings}`, references as `{ref: targetId}`. Tree traversal for finding objects by ID. Introduces `astReferenceTo(obj)` for creating reference values. Defines the initial example AST: a "Rental" record type with attributes like "rental price" (currency), "discount" (percentage), "damaged" (boolean).

### Ch 4 — Projecting the AST (p.74–95)

Maps AST nodes to visual UI. Each concept has a **projection function** that produces React components. `projectionFor(astObject)` dispatches on concept. Record Type projects as: keyword "Record Type" + name + table of attributes. Attribute projects as a table row: name | type | initial value. Data Type projects as a dropdown. Uses CSS classes for styling keywords, placeholders. The projection is **read-only** at this stage — display only, no editing. Recursive composition: parent projections call child projections.

### Ch 5 — Editing Values in the Projection (p.96–124)

Makes projected values **editable**. Value widgets: text input for names, dropdown for type selection, number input for numeric values, checkbox for booleans. Each widget reads from and writes to the AST settings map. Introduces **selection/focus state** — tracking which AST object and setting key is currently being edited. The "initial value" field shows different widgets depending on attribute type (number input for currency/percentage, checkbox for boolean, text for date range). MobX observability triggers re-rendering on AST changes (not needed in immediate-mode UI).

### Ch 6 — Editing Objects in the Projection (p.125–163)

Structural editing: **adding and deleting** AST objects. "Add Attribute" button appends new attribute to record type's children. Delete button per attribute row removes it from parent's array. Introduces **references** between AST nodes — `Attribute Reference` concept with a `ref` setting pointing to another attribute's ID. Dropdown widget lists valid reference targets. Reference resolution: walk AST to find target by ID. Also covers adding "value kind" selector: initial value vs. computed value. Adds cross-reference constraints (target must exist).

### Ch 7 — Implementing Persistence and Transportation of ASTs (p.164–197)

JSON serialization/deserialization. **Serialize**: recursive walk producing JSON with concept, id, settings. References serialize as `{"ref": "target-id"}`. **Deserialize**: two-pass approach — (1) build AST tree from JSON, (2) resolve references by ID lookup. File save/load. Also covers **transportation** — sending AST over network. Discusses migration strategies when DSL schema changes. Introduces observable wrapper for persistence integration.

### Ch 8 — Generating Code from the AST (p.198–232)

Template-based **code generation** from DSL content. Generates JavaScript code that can process rental data at runtime. A `generateCode(astObject)` function walks the AST and emits code strings. Record types generate JS classes/objects. Attributes become properties. Initial values become defaults. Computed values generate getter expressions. The generated code can be executed independently of the editor. Discusses code generation strategies: string concatenation, template engines, AST-to-AST transforms.

### Ch 9 — Preventing Things from Blowing Up (p.233–270)

**Constraints and validation**. `issuesFor(astObject)` returns array of issue objects with message, object reference, and setting key. Validation rules: attribute name must be non-empty, attribute names must be unique within a record type, initial value type must match attribute type, references must resolve to existing targets. Issues displayed **inline** — red styling on invalid fields, error messages below. Also validates expression trees: operands must have compatible types. Constraint checking runs on every AST change.

### Ch 10 — Managing Change (p.271–289)

Addresses **DSL evolution** over time. When the DSL metamodel changes, existing serialized AST content may become invalid. **Migration** strategies: version stamps on serialized content, migration functions that transform old format to new. Discusses backward compatibility, deprecation of concepts, adding new required settings with defaults. Practical advice on managing DSL versions in production. Schema evolution parallels with database migrations.

### Ch 11 — Implementing Expressions: Binary Operations (p.290–315)

Introduces **expression trees** as AST subtrees. **Binary Expression** concept: has `left` (child AST expression), `operator` (enum: +, -, *, /), and `right` (child AST expression). **Number Literal** concept: has numeric `value`. **Attribute Reference** in expressions: references another attribute's value. Recursive `projectionForExpression` renders expressions inline. Expressions used for computed attribute values. Placeholder concept for incomplete/empty expression slots.

### Ch 12 — Implementing Expressions: Order of Operations (p.316–343)

Handles **operator precedence** and parenthesization. `precedenceOf(operator)` returns numeric precedence (multiplicative > additive). Projection adds parentheses when a child expression has lower precedence than parent. **Side transforms**: typing an operator after a completed expression wraps it — the existing expression becomes the left operand of a new binary expression. Precedence-aware restructuring: when new operator has higher precedence than parent, "steals" the right operand. Delete within expressions replaces subtree with placeholder.

### Ch 13 — Implementing a Type System (p.344–367)

Defines **DSL types**: Amount, Percentage, Date Range, Boolean. `typeOf(expression, context)` infers types: number literals → Amount (default), attribute references → declared attribute type, binary expressions → apply operator rules. **Operator type rules**: amount + amount = amount, amount × percentage = amount, percentage + percentage = percentage, etc. `areTypesEqual(t1, t2)` for comparison. Type errors become constraints: "operand types incompatible with operator". Type information displayed in expression projection for debugging. Types represented as simple objects/enums, not AST nodes.

### Ch 14 — Implementing Business Rules (p.368–398)

Adds **business rules** to the DSL: "When [condition] Then [effect]". Condition is a boolean expression (comparisons, logical operators). Effects include: **Increment** attribute by expression value, **Set** attribute to expression value. Business Rule concept has condition and consequence settings. Projection: tabular "When | condition | Then | effect". New operators for conditions: <, <=, ==, &&, ||. Extends type system: comparison operators produce Boolean type. Code generation for business rules: generates conditional logic. Rules added as children of record type.

### Ch 15 — Some Topics We Didn't Cover (p.399–420)

Survey of advanced topics. **Textual DSLs** — parsing text into ASTs using grammars (ANTLR, PEG). **Metamodels** — formal definition of DSL structure (concepts, their settings, types, constraints) as data. **Language workbenches** — tools that generate editors from metamodels (JetBrains MPS, Spoofax, Xtext). **Projectional editing in MPS** — cells, editor definitions, intentions. Comparison of projectional vs. textual approaches. Mentions **Langium** for textual DSLs in TypeScript. Discusses when to choose projectional vs. textual editing.

## JS-to-Odin Architecture Mapping

| Book (JS/React/MobX) | Odin Equivalent |
|---|---|
| AST object `{concept, id, settings}` | `Ast_Object` struct with `Concept` enum |
| `newAstObject()` | `make_ast_object()` proc + arena allocator |
| Settings as JS object | `map[string]Setting_Value` |
| React components | microui widget procs |
| MobX observables | Not needed (immediate mode re-renders every frame) |
| `Array.map/filter/reduce` | `for` loops over slices |
| UUID generation | Simple incrementing ID counter or `core:crypto` |
| JSON via `JSON.stringify/parse` | `core:encoding/json` |
| Module imports | Odin package system |
| Closures/arrow functions | Procedures (pass context via parameters) |
| `instanceof` / concept check | Tagged union `switch` |
| CSS class styling | microui color overrides / raylib draw calls |
| String concatenation codegen | `core:strings.Builder` |

## Key Odin Idioms for This Project

- **Tagged unions** (`union`) for variant types: AST concepts, setting values, expression types, DSL types
- **Arena allocator** for AST node lifetime management — all nodes live for the session
- `map[string]T` for settings dictionaries
- `[dynamic]T` for growable child lists
- `switch v in variant` for concept dispatch (replaces JS `instanceof` / concept string checks)
- `fmt.tprintf` / `fmt.ctprintf` for temporary string formatting (already used in `main.odin`)
- `core:strings.Builder` for code generation output
- Procedures with explicit context parameters instead of closures

## Build & Run

```
odin build .
./lwb_odin
```
