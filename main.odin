package main

import "core:fmt"
import "core:mem"
import "core:unicode/utf8"

import rl "vendor:raylib"
import mu "vendor:microui"

// Global state
mu_ctx: mu.Context
input_buf: [256]u8
input_len: int
output_text: string
rental_ast: ^Ast_Object

main :: proc() {
	// Arena allocator for AST lifetime
	ast_arena: mem.Arena
	ast_buf: [1024 * 64]u8
	mem.arena_init(&ast_arena, ast_buf[:])
	ast_allocator := mem.arena_allocator(&ast_arena)

	// Build and print the initial AST
	rental_ast = build_rental_ast(ast_allocator)
	fmt.println("=== Rental AST ===")
	print_ast(rental_ast)
	fmt.println("=== End AST ===")

	rl.InitWindow(800, 480, "LWB Odin")
	defer rl.CloseWindow()
	rl.SetTargetFPS(60)

	mu.init(&mu_ctx)
	mu_ctx.text_width = mu_text_width
	mu_ctx.text_height = mu_text_height

	for !rl.WindowShouldClose() {
		handle_input(&mu_ctx)

		mu.begin(&mu_ctx)
		if mu.window(&mu_ctx, "Demo", {50, 50, 300, 300}) {
			mu.layout_row(&mu_ctx, {-1}, 25)
			mu.label(&mu_ctx, "Enter some text:")
			mu.layout_row(&mu_ctx, {-1}, 25)
			mu.textbox(&mu_ctx, input_buf[:], &input_len)
			mu.layout_row(&mu_ctx, {-1}, 25)
			if .SUBMIT in mu.button(&mu_ctx, "Submit") {
				output_text = fmt.tprintf("%s", string(input_buf[:input_len]))
			}
			mu.layout_row(&mu_ctx, {-1}, 25)
			mu.label(&mu_ctx, output_text if len(output_text) > 0 else " ")
		}
		mu.end(&mu_ctx)

		rl.BeginDrawing()
		rl.ClearBackground(rl.RAYWHITE)
		rl.DrawText("LWB Odin Demo", 10, 10, 20, rl.DARKGRAY)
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
			rl.DrawText(
				strings_to_cstring(c.str),
				c.pos[0], c.pos[1], 18,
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
	return rl.MeasureText(fmt.ctprintf("%s", str), 18)
}

mu_text_height :: proc(font: mu.Font) -> i32 {
	return 18
}

// Helper to convert an Odin string to a cstring for raylib.
// Uses fmt.ctprintf which returns a temporary cstring valid for the frame.
strings_to_cstring :: proc(s: string) -> cstring {
	return fmt.ctprintf("%s", s)
}
