--!strict
-- Pure string helpers.

local format = {}

-- Ids can exceed 2^31 (remote panes carry the host in high bits); %.0f keeps them exact.
function format.id(n: number): string
	return string.format("%.0f", n)
end

-- The folder a path ends in, for a tab's second line: a home directory is "~", the root "/".
-- Nil for an unknown path.
-- Return the current folder and up to two parents inside ~/projects/<group>/<workspace>.
-- Outside that layout only show the current folder, never an unrelated ancestor.
function format.folder(path: string): (string?, string?)
	local normalized = string.gsub(path, "/+", "/")
	local trimmed = string.gsub(normalized, "[/\\]+$", "")
	if trimmed == "" then
		return (if path ~= "" then "/" else nil), nil
	end
	if trimmed == "~" or string.find(trimmed, "^/Users/[^/]+$") or string.find(trimmed, "^/home/[^/]+$") then
		return "~", nil
	end
	local homePath = string.match(trimmed, "^/Users/[^/]+/(.+)$")
		or string.match(trimmed, "^/home/[^/]+/(.+)$")
		or string.match(trimmed, "^~/(.+)$")
	local parents = homePath and string.match(homePath, "^projects/[^/]+/(.+)/[^/]+$")
	local prefix = parents and (string.match(parents, "[^/]+/[^/]+$") or parents)
	return string.match(trimmed, "[^/\\]+$"), prefix
end

local LIMB = 10 ^ 7

-- limbs (little-endian, base LIMB) = limbs * m + a; every step stays far below 2^53.
local function mul_add(limbs: { number }, m: number, a: number)
	local carry = a
	for i = 1, #limbs do
		local v = limbs[i] * m + carry
		limbs[i] = v % LIMB
		carry = math.floor(v / LIMB)
	end
	while carry > 0 do
		table.insert(limbs, carry % LIMB)
		carry = math.floor(carry / LIMB)
	end
end

-- A block's id as Tern's window markup writes it (`data-pane`). There a remote host's block has its
-- full 64-bit id: a host byte, 24 generation bits and a 32-bit counter. Tern 0.9.58
-- packs remote ids below 2^53 for Luau. The shifts below are inferred from live ids.
-- Only copy the generation bits that fit below the host byte in the markup.
function format.dom_id(n: number): string
	if n < 2 ^ 52 then
		return format.id(n)
	end
	local slot = math.floor(n / 2 ^ 46) % 2 ^ 6
	local generation = math.floor(n / 2 ^ 20) % 2 ^ 24
	local counter = n % 2 ^ 20
	-- slot * 2^56 + generation * 2^32 + counter is past a double's exact range.
	local limbs: { number } = {}
	mul_add(limbs, 1, slot * 2 ^ 24 + generation)
	mul_add(limbs, 2 ^ 16, 0)
	mul_add(limbs, 2 ^ 16, counter)
	local parts = { string.format("%d", limbs[#limbs]) }
	for i = #limbs - 1, 1, -1 do
		table.insert(parts, string.format("%07d", limbs[i]))
	end
	return table.concat(parts)
end

return format
