--!strict
-- Pure string helpers.

local format = {}

-- Ids can exceed 2^31 (remote panes carry the host in high bits); %.0f keeps them exact.
function format.id(n: number): string
	return string.format("%.0f", n)
end

return format
