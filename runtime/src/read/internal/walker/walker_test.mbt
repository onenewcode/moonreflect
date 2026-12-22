///|
test "walk limits and enter_node transitions" {
  assert_true(@walker.valid_walk_limits(0, 0))
  assert_true(@walker.valid_walk_limits(64, 100000))
  assert_false(@walker.valid_walk_limits(-1, 0))
  assert_false(@walker.valid_walk_limits(0, -1))
  assert_eq(@walker.enter_node(0, 0, 0, 0), { ok: false, next_visits: 0, })
  assert_eq(@walker.enter_node(1, 0, 0, 1), { ok: false, next_visits: 0, })
  assert_eq(@walker.enter_node(0, 2, 0, 2), { ok: true, next_visits: 1, })
  assert_eq(@walker.enter_node(1, 2, 1, 2), { ok: true, next_visits: 2, })
  assert_eq(@walker.enter_node(2, 2, 2, 2), { ok: false, next_visits: 2, })
  assert_eq(@walker.next_depth(0, 64), 1)
}

///|
test "utf8 byte width and bounded accumulation" {
  assert_eq(@walker.utf8_char_width(0x41), 1)
  assert_eq(@walker.utf8_char_width(0x7f), 1)
  assert_eq(@walker.utf8_char_width(0x80), 2)
  assert_eq(@walker.utf8_char_width(0x7ff), 2)
  assert_eq(@walker.utf8_char_width(0x800), 3)
  assert_eq(@walker.utf8_char_width(0xffff), 3)
  assert_eq(@walker.utf8_char_width(0x10000), 4)
  assert_eq(@walker.accumulate_utf8_bytes(0, 0x41, 10), 1)
  assert_eq(@walker.accumulate_utf8_bytes(7, 0x10000, 10), -1)
  assert_eq(@walker.accumulate_utf8_bytes(6, 0x10000, 10), 10)
}
