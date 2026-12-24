return function(t)
	local Json, Util = t.ns.Json, t.ns.Util

	t.eq("keys are sorted", Json.encode({ b = 1, a = "x" }), '{"a":"x","b":1}')
	t.eq("empty array", Json.encode(Json.array()), "[]")
	t.eq("empty object", Json.encode({}), "{}")
	t.eq("nested", Json.encode({ list = { 1, 2.5, false } }), '{"list":[1,2.5,false]}')
	t.eq("escapes", Json.encode('a"b\\c\n\1'), '"a\\"b\\\\c\\n\\u0001"')
	t.eq("UTF-8 is untouched", Json.encode("Свежеватель"), '"Свежеватель"')
	t.eq("large integers stay exact", Json.encode(1766600000123), "1766600000123")
	t.eq("infinity is dropped", Json.encode({ x = math.huge }), "{}")

	local secret = {}
	local saved = issecretvalue
	issecretvalue = function(value)
		return value == secret
	end
	t.eq("secret field is dropped", Json.encode({ a = 1, b = secret }), '{"a":1}')
	t.eq("plain hides secrets", Util.plain(secret), nil)
	issecretvalue = saved

	t.eq("call passes results through", select("#", Util.call(function() return 1, nil, 3 end)), 3)
	t.eq("call survives errors", Util.call(error, "x"), nil)
	t.eq("call survives a missing function", Util.call(nil), nil)
end
