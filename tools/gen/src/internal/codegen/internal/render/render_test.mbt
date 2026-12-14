///|
test "renderer advances within its finite work list" {
  assert_eq(@render.advance_render_cursor(0, 1), 1)
  assert_eq(@render.advance_render_cursor(199, 200), 200)
}
