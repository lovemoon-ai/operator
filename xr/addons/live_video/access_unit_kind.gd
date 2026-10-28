extends RefCounted
## Classifies Annex-B access units by NAL header, reading only the leading
## bytes of each part (never the whole slice payload). Shared by the UDP loss
## gate and the stale-frame gate, which both resume at a random-access unit.

const INTER := 0
const RANDOM_ACCESS := 1
const PARAMETER_SETS := 2
## Only the leading non-VCL NALs of a part are scanned for further start codes;
## parameter sets and SEI are small, so an IDR slice header follows within this.
const NAL_SCAN_LIMIT := 1024


static func classify(parts: Array[PackedByteArray], codec: String) -> int:
	var hevc := codec == "hevc"
	var saw_vcl := false
	var saw_param := false
	for part in parts:
		var limit := mini(part.size(), NAL_SCAN_LIMIT)
		var i := 0
		while i + 3 < limit:
			if part[i] != 0 or part[i + 1] != 0:
				i += 1
				continue
			var header := -1
			if part[i + 2] == 1:
				header = i + 3
			elif part[i + 2] == 0 and part[i + 3] == 1:
				header = i + 4
			if header < 0 or header >= part.size():
				i += 1
				continue
			var nal_type: int = ((part[header] >> 1) & 0x3F) if hevc else (part[header] & 0x1F)
			if hevc:
				if nal_type >= 16 and nal_type <= 21:
					return RANDOM_ACCESS
				if nal_type <= 31:
					saw_vcl = true
					break
				if nal_type >= 32 and nal_type <= 34:
					saw_param = true
			else:
				if nal_type == 5:
					return RANDOM_ACCESS
				if nal_type >= 1 and nal_type <= 4:
					saw_vcl = true
					break
				if nal_type == 7 or nal_type == 8:
					saw_param = true
			i = header + 1
	if saw_param and not saw_vcl:
		return PARAMETER_SETS
	return INTER


static func classify_one(access_unit: PackedByteArray, codec: String) -> int:
	var parts: Array[PackedByteArray] = [access_unit]
	return classify(parts, codec)
