extends Node

class_name ProfanityFilter

const arr_bad = [
'faggot',
'shit',
'fuck',
'jigaboo',
'jiggaboo',
'jiggerboo',
'kike',
'nig nog',
'nigga',
'nigger',
'pussy',
'gook',
'raping',
'rapist',
'shemale',
'slanteye',
'towelhead',
'tranny',
'white pride',
]

static func filter(text: String):
	var mask = ["!", "@", "#", "$", "%", "^", "~"]
	randomize()
	for word in arr_bad:
		var replacement = ""
		for i in range(len(word)):
			replacement += mask[randi() % mask.size()]
		text = text.replacen(word, replacement)
	return text

static func escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")

static func sanitize_color_hex(color: String, fallback: String = "ffffff") -> String:
	var out = ""
	for i in range(color.length()):
		var c = color[i]
		if c in "0123456789abcdefABCDEF":
			out += c
	if not out.length() in [3, 4, 6, 8]:
		return fallback
	return out

static func display_text(text: String) -> String:
	return escape_bbcode(filter(str(text)))
