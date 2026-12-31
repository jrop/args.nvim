const M = {}

-- The spec is validated before parsing, so the lookups below cannot miss.

--- @class args.Handler
--- @field name string
--- @field type 'boolean'|'string'|'number'
--- @field flag boolean
--- @field multiple boolean

--- @class args.Compiled
--- @field aliases table<string, string>
--- @field handlers table<string, args.Handler>
--- @field commands table<string, args.Compiled>

--- @type table<string, 'boolean'|'string'|'number'>
const option_types = { boolean = 'boolean', string = 'string', number = 'number' }

--- @param message string
--- @return never
local function fail(message) error(message, 0) end

--- @param aliases table<string, string>
--- @param name string
--- @return string
local function resolve(aliases, name)
  const seen = {}
  while aliases[name] do
    if seen[name] then fail(('alias cycle at %s'):format(name)) end
    seen[name] = true
    name = aliases[name]
  end
  return name
end

--- @param name string
--- @param definition unknown
--- @return args.Handler
local function handler(name, definition)
  local multiple = false
  if type(definition) == 'table' then
    if #definition ~= 1 then fail(('array type for %s must have one element'):format(name)) end
    definition, multiple = definition[1], true
  end
  const kind = option_types[definition]
  if not kind then fail(('invalid type for %s: %s'):format(name, tostring(definition))) end
  return { name = name, type = kind, flag = kind == 'boolean', multiple = multiple }
end

--- @param spec table<unknown, unknown>
--- @return args.Compiled
local function build(spec)
  --- @type args.Compiled
  const compiled = { aliases = {}, handlers = {}, commands = {} }

  for name, definition in pairs(spec) do
    if type(name) ~= 'string' or name == '' then
      fail(('invalid spec key: %s'):format(tostring(name)))
    end

    if name:sub(1, 1) ~= '-' then
      if name == '_' then fail 'command name must not be _' end
      if type(definition) ~= 'table' then fail(('spec for %s must be a table'):format(name)) end
      compiled.commands[name] = build(definition)
    else
      if name == '-' or name == '--' then fail(('invalid option name: %s'):format(name)) end
      if name:find('=', 1, true) then fail(('option name must not contain =: %s'):format(name)) end
      if name:sub(1, 2) ~= '--' and #name ~= 2 then
        fail(('short option must have one character: %s'):format(name))
      end

      if type(definition) == 'string' and definition:sub(1, 1) == '-' then
        compiled.aliases[name] = definition
      else
        compiled.handlers[name] = handler(name, definition)
      end
    end
  end

  for alias in pairs(compiled.aliases) do
    if not compiled.handlers[resolve(compiled.aliases, alias)] then
      fail(('alias %s does not resolve to a declared option'):format(alias))
    end
  end

  return compiled
end

--- @param value string
--- @param handler args.Handler
--- @return boolean
local function option_like(value, handler)
  if #value < 2 or value:sub(1, 1) ~= '-' then return false end
  return not (handler.type == 'number' and tonumber(value) ~= nil)
end

--- Take the next argument as an option value, guarding against option-like
--- words. Number options accept a numeric word such as `-5`.
--- @param argv string[]
--- @param index integer
--- @param handler args.Handler
--- @param spelling string
--- @return string, integer
local function take_value(argv, index, handler, spelling)
  const value = argv[index + 1]
  if value == nil or option_like(value, handler) then
    fail(('option requires argument: %s'):format(spelling))
  end
  return value, index + 1
end

--- Parse `argv` from `start` with one compiled spec level, returning that
--- level's result. A command word selects a child spec and nests its result.
--- @param compiled args.Compiled
--- @param argv string[]
--- @param start integer
--- @return table
local function parse_level(compiled, argv, start)
  const aliases, handlers = compiled.aliases, compiled.handlers
  const positionals = {} --- @type string[]
  const result = { _ = positionals } --- @type table<string, unknown>
  local index = start

  -- A bare number option counts its occurrences, so `nil` means "increment".
  --- @param handler args.Handler
  --- @param value? string|number|boolean
  local function apply(handler, value)
    if handler.type == 'number' then
      if value == nil then
        const count = result[handler.name]
        value = (type(count) == 'number' ? count : 0) + 1
      else
        value = tonumber(value)
        if value == nil then fail(('expected a number for %s'):format(handler.name)) end
      end
    end
    if handler.multiple then
      local list = result[handler.name]
      if type(list) ~= 'table' then
        list = {}
        result[handler.name] = list
      end
      list[#list + 1] = value
    else
      result[handler.name] = value
    end
  end

  -- Resolve a spelling to its canonical handler before reading a value, so an
  -- alias needs no storage or type rules of its own.
  --- @param spelling string
  --- @return args.Handler
  local function lookup(spelling)
    const handler = handlers[resolve(aliases, spelling)]
    if not handler then fail(('unknown or unexpected option: %s'):format(spelling)) end
    return handler
  end

  local function long_option(word)
    local name, value = word:match '^%-%-([^=]+)=(.*)$'
    const spelling = name ? ('--' .. name) : word
    const handler = lookup(spelling)

    if handler.flag then
      if value ~= nil then fail(('option does not take a value: %s'):format(spelling)) end
      apply(handler, true)
    else
      if value == nil then
        value, index = take_value(argv, index, handler, spelling)
      end
      apply(handler, value)
    end
  end

  local function short_option(word)
    local i = 2
    while i <= #word do
      const spelling = '-' .. word:sub(i, i)
      const handler = lookup(spelling)
      const tail = word:sub(i)
      const counting = #tail > 1
        and handler.type == 'number'
        and not handler.multiple
        and tail == tail:sub(1, 1):rep(#tail)

      if handler.flag then
        apply(handler, true)
      elseif counting then
        for _ = 1, #tail do
          apply(handler, nil)
        end
        return
      elseif i < #word then
        fail(
          ('option requires argument (but was followed by another short argument): %s'):format(
            spelling
          )
        )
      else
        local value
        value, index = take_value(argv, index, handler, spelling)
        apply(handler, value)
      end
      i += 1
    end
  end

  while index <= #argv do
    const word = assert(argv[index])

    if word == '--' then
      for i = index + 1, #argv do
        positionals[#positionals + 1] = argv[i]
      end
      break
    end

    if #word > 1 and word:sub(1, 1) == '-' then
      if word:sub(1, 2) == '--' then
        long_option(word)
      else
        short_option(word)
      end
    else
      const command = compiled.commands[word]
      if command then
        result[word] = parse_level(command, argv, index + 1)
        return result
      end
      if next(compiled.commands) then fail(('unknown command: %s'):format(word)) end
      positionals[#positionals + 1] = word
    end

    index += 1
  end

  return result
end

--- Parse an argument vector with an `arg`-style specification.
---
--- The spec maps a spelling (`--name`, `-n`) to `boolean`, `string`, `number`,
--- an array wrapping one of those for repeated values, or another spelling for
--- an alias. A key that does not begin with `-` is a command with its own spec.
--- Positionals are returned in `_`, and each command nests its result.
--- @param spec table
--- @param argv string[]
--- @return table
function M.parse(spec, argv)
  if type(spec) ~= 'table' then fail 'spec must be a table' end
  if type(argv) ~= 'table' then fail 'argv must be a table' end
  for i, word in ipairs(argv) do
    if type(word) ~= 'string' then
      fail(('argv[%d] must be a string, not %s'):format(i, tostring(word)))
    end
  end

  return parse_level(build(spec), argv, 1)
end

return M
