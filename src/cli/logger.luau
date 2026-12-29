local Archivist = require("@lpm/archivist@v0.3.1")
local io = require("@std/io")

local formatter = Archivist.createPrettyFormatter()

-- Archivist's default console sink writes to stdout, which would mix log lines
-- into piped JSON from `extract` or Markdown from `diff`.
local stderrSink = Archivist.createCallbackSink(function(record)
	io.ewrite(`{formatter.format(record)}\n`)
end)

return Archivist.createLogger("LuauApi", {
	sinks = { stderrSink },
})
