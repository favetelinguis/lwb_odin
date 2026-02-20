package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:unicode/utf8"

import rl "vendor:raylib"
import mu "vendor:microui"

// Global state
mu_ctx: mu.Context
rental_ast: ^Ast_Object
ast_allocator: mem.Allocator
app_font: rl.Font
FONT_SIZE :: 18
FONT_SPACING :: 1

main :: proc() {
	// Arena allocator for AST lifetime
	ast_arena: mem.Arena
	ast_buf: [1024 * 64]u8
	mem.arena_init(&ast_arena, ast_buf[:])
	ast_allocator = mem.arena_allocator(&ast_arena)

	// Try to load AST from file, fall back to building default
	if os.exists(AST_FILE_PATH) {
		loaded, ok := load_ast_from_file(AST_FILE_PATH, ast_allocator)
		if ok {
			rental_ast = loaded
			next_id = find_max_id(rental_ast)
			fmt.println("Loaded AST from", AST_FILE_PATH)
		} else {
			rental_ast = build_rental_ast(ast_allocator)
			fmt.println("Failed to load, using default AST")
		}
	} else {
		rental_ast = build_rental_ast(ast_allocator)
		fmt.println("No save file found, using default AST")
	}
	print_ast(rental_ast)

	rl.InitWindow(1280, 600, "LWB Odin")
	defer rl.CloseWindow()
	rl.SetTargetFPS(60)

	app_font = rl.LoadFontEx("assets/JetBrainsMono-Regular.ttf", FONT_SIZE, nil, 0)
	defer rl.UnloadFont(app_font)

	mu.init(&mu_ctx)
	mu_ctx.text_width = mu_text_width
	mu_ctx.text_height = mu_text_height
	init_editor_state()

	for !rl.WindowShouldClose() {
		handle_input(&mu_ctx)

		current_issues = collect_all_issues(rental_ast)

		mu.begin(&mu_ctx)
		if mu.window(&mu_ctx, "AST Projection", {10, 40, 1260, 550}) {
			project_ast(&mu_ctx, rental_ast)
		}
		mu.end(&mu_ctx)

		rl.BeginDrawing()
		rl.ClearBackground(rl.RAYWHITE)
		rl.DrawTextEx(app_font, "LWB Odin Demo", {10, 10}, 20, FONT_SPACING, rl.DARKGRAY)
		render_mu(&mu_ctx)
		rl.EndScissorMode()
		rl.EndDrawing()
	}
}

handle_input :: proc(ctx: ^mu.Context) {
	// Mouse position
	mouse_pos := rl.GetMousePosition()
	mu.input_mouse_move(ctx, i32(mouse_pos.x), i32(mouse_pos.y))

	// Mouse wheel
	wheel := rl.GetMouseWheelMoveV()
	mu.input_scroll(ctx, i32(wheel.x * -30), i32(wheel.y * -30))

	// Mouse buttons
	mouse_buttons := [?]struct {
		rl_btn: rl.MouseButton,
		mu_btn: mu.Mouse,
	}{
		{.LEFT, .LEFT},
		{.RIGHT, .RIGHT},
		{.MIDDLE, .MIDDLE},
	}
	for btn in mouse_buttons {
		if rl.IsMouseButtonPressed(btn.rl_btn) {
			mu.input_mouse_down(ctx, i32(mouse_pos.x), i32(mouse_pos.y), btn.mu_btn)
		}
		if rl.IsMouseButtonReleased(btn.rl_btn) {
			mu.input_mouse_up(ctx, i32(mouse_pos.x), i32(mouse_pos.y), btn.mu_btn)
		}
	}

	// Text input
	for {
		ch := rl.GetCharPressed()
		if ch == 0 do break
		buf, n := utf8.encode_rune(ch)
		mu.input_text(ctx, string(buf[:n]))
	}

	// Keyboard keys
	key_map := [?]struct {
		rl_key: rl.KeyboardKey,
		mu_key: mu.Key,
	}{
		{.BACKSPACE, .BACKSPACE},
		{.DELETE, .DELETE},
		{.ENTER, .RETURN},
		{.LEFT, .LEFT},
		{.RIGHT, .RIGHT},
		{.HOME, .HOME},
		{.END, .END},
		{.LEFT_SHIFT, .SHIFT},
		{.RIGHT_SHIFT, .SHIFT},
		{.LEFT_CONTROL, .CTRL},
		{.RIGHT_CONTROL, .CTRL},
		{.LEFT_ALT, .ALT},
		{.RIGHT_ALT, .ALT},
		{.A, .A},
		{.X, .X},
		{.C, .C},
		{.V, .V},
	}
	for key in key_map {
		if rl.IsKeyPressed(key.rl_key) {
			mu.input_key_down(ctx, key.mu_key)
		}
		if rl.IsKeyReleased(key.rl_key) {
			mu.input_key_up(ctx, key.mu_key)
		}
	}
}

render_mu :: proc(ctx: ^mu.Context) {
	cmd: ^mu.Command
	for variant in mu.next_command_iterator(ctx, &cmd) {
		switch c in variant {
		case ^mu.Command_Clip:
			rl.EndScissorMode()
			rl.BeginScissorMode(c.rect.x, c.rect.y, c.rect.w, c.rect.h)
		case ^mu.Command_Rect:
			rl.DrawRectangle(
				c.rect.x, c.rect.y, c.rect.w, c.rect.h,
				transmute(rl.Color) c.color,
			)
		case ^mu.Command_Text:
			rl.DrawTextEx(
				app_font,
				strings_to_cstring(c.str),
				{f32(c.pos[0]), f32(c.pos[1])},
				FONT_SIZE, FONT_SPACING,
				transmute(rl.Color) c.color,
			)
		case ^mu.Command_Icon:
			// Draw a small placeholder rectangle for icons
			r := c.rect
			x := r.x + (r.w - r.h) / 4
			y := r.y + r.h / 4
			w := r.h / 2
			h := r.h / 2
			rl.DrawRectangle(x, y, w, h, transmute(rl.Color) c.color)
		case ^mu.Command_Jump:
			// handled internally by microui
		}
	}
}

mu_text_width :: proc(font: mu.Font, str: string) -> i32 {
	size := rl.MeasureTextEx(app_font, fmt.ctprintf("%s", str), FONT_SIZE, FONT_SPACING)
	return i32(size.x)
}

mu_text_height :: proc(font: mu.Font) -> i32 {
	return FONT_SIZE
}

// Helper to convert an Odin string to a cstring for raylib.
// Uses fmt.ctprintf which returns a temporary cstring valid for the frame.
strings_to_cstring :: proc(s: string) -> cstring {
	return fmt.ctprintf("%s", s)
}
