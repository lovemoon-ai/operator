extends RefCounted
## Content-sized status cards. Quantized widths avoid reallocating an OpenXR
## swapchain for every timer digit or small change in a measured host rate.
const MIN_WIDTH := 320
const MAX_WIDTH := 768
const WIDTH_STEP := 64
const PADDING := 52


static func fit(label: Label, extra_width: int, minimum_height: int) -> Vector2i:
	var font := label.get_theme_font("font")
	var font_size := label.get_theme_font_size("font_size")
	var natural_width := 0.0
	for line in label.text.split("\n"):
		natural_width = maxf(natural_width, font.get_string_size(
			line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size
		).x)
	var width := clampi(
		ceili((natural_width + PADDING + extra_width) / WIDTH_STEP) * WIDTH_STEP,
		MIN_WIDTH, MAX_WIDTH
	)
	var text_width := width - PADDING - extra_width
	var text_size := font.get_multiline_string_size(
		label.text, HORIZONTAL_ALIGNMENT_CENTER, text_width, font_size, -1,
		TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	)
	# Leave room for Label's inter-line spacing as well as the card's padding.
	var line_count := maxi(1, ceili(text_size.y / font.get_height(font_size)))
	var height := maxi(minimum_height, ceili(text_size.y) + 36
		+ line_count * label.get_theme_constant("line_spacing"))
	return Vector2i(width, height)
