--!strict
-- Small math helpers shared by client and server.

local MathUtil = {}

function MathUtil.isFiniteNumber(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

function MathUtil.isSafeInteger(n: any): boolean
	return MathUtil.isFiniteNumber(n) and math.floor(n) == n and math.abs(n) <= 2 ^ 53
end

-- Returns a unit vector or nil if the value is not a finite, non-degenerate Vector3.
function MathUtil.sanitizeDirection(v: any): Vector3?
	if typeof(v) ~= "Vector3" then
		return nil
	end
	if not (MathUtil.isFiniteNumber(v.X) and MathUtil.isFiniteNumber(v.Y) and MathUtil.isFiniteNumber(v.Z)) then
		return nil
	end
	local m = v.Magnitude
	if m < 1e-3 or m > 1e6 then
		return nil
	end
	return v / m
end

function MathUtil.angleBetween(a: Vector3, b: Vector3): number
	local d = math.clamp(a.Unit:Dot(b.Unit), -1, 1)
	return math.deg(math.acos(d))
end

function MathUtil.flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function MathUtil.easeInOut(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

function MathUtil.formatInt(n: number): string
	local s = tostring(math.floor(n))
	local neg = string.sub(s, 1, 1) == "-"
	if neg then
		s = string.sub(s, 2)
	end
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return (if neg then "-" else "") .. out
end

function MathUtil.formatSeconds(s: number): string
	s = math.max(0, math.ceil(s))
	if s >= 60 then
		return string.format("%d:%02d", s // 60, s % 60)
	end
	return tostring(s) .. "s"
end

return MathUtil
