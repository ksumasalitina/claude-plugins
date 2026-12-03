# Turns one agent's hook payload into the canonical Claude Code shape (see agent.sh).
# Input: the raw payload. $agent: the agent id. Field names follow each agent's hook docs;
# where the docs don't name a field, several spellings are accepted.

def str: if type == "string" then . else null end;
def obj: if type == "object" then . elif type == "string" then (try fromjson catch {}) | (if type == "object" then . else {} end) else {} end;
def first_str(f): [f | str | select(. != null and . != "")] | first;

# Event names -> Claude's.
def event_name:
  {
    "sessionStart": "SessionStart", "TaskStart": "SessionStart", "TaskResume": "SessionStart",
    "preToolUse": "PreToolUse", "BeforeTool": "PreToolUse",
    "postToolUse": "PostToolUse", "AfterTool": "PostToolUse",
    "agentStop": "Stop", "stop": "Stop", "AfterAgent": "Stop", "TaskComplete": "Stop",
    "notification": "Notification",
    "beforeShellExecution": "PreToolUse", "beforeReadFile": "PreToolUse", "beforeMCPExecution": "PreToolUse",
    "afterFileEdit": "PostToolUse", "afterShellExecution": "PostToolUse",
    "pre_read_code": "PreToolUse", "pre_write_code": "PreToolUse", "pre_run_command": "PreToolUse", "pre_mcp_tool_use": "PreToolUse",
    "post_write_code": "PostToolUse", "post_run_command": "PostToolUse", "post_cascade_response": "Stop"
  }[.] // .;

# Tool names -> Claude's (Grok, Copilot, Codex, Gemini, Cline, Cursor presets).
def tool_name:
  {
    "run_terminal_command": "Bash", "Shell": "Bash", "bash": "Bash", "powershell": "Bash", "shell": "Bash",
    "local_shell": "Bash", "exec_command": "Bash", "shell_command": "Bash", "container.exec": "Bash",
    "run_shell_command": "Bash", "execute_command": "Bash",
    "read_file": "Read", "view": "Read", "read_many_files": "Read", "hashline_read": "Read",
    "search_replace": "Edit", "hashline_edit": "Edit", "StrReplace": "Edit", "edit": "Edit", "str_replace_editor": "Edit",
    "replace": "Edit", "replace_in_file": "Edit", "apply_patch": "Edit", "ApplyPatch": "Edit", "EditNotebook": "Edit",
    "write": "Write", "create": "Write", "write_file": "Write", "write_to_file": "Write",
    "run_command": "Bash", "edit_file": "Edit",
    "read": "Read", "multiedit": "Edit", "patch": "Edit"
  }[.] // .;

# Paths named by an apply_patch patch.
def patch_files: [scan("\\*\\*\\* (?:Update|Add|Delete) File: ([^\\n]+)") | .[0]] | unique;

def command_text: if type == "array" then (if (.[0] // "" | test("^(ba|z)?sh$")) and (.[1] // "" | test("^-l?c$")) then .[2] else join(" ") end) else str end;

# Grok: server__tool. Antigravity: mcp_<server>_<tool> (one underscore; the split point is unknown, so the
# rest is kept whole: db-guard only looks for database words in the name).
def mcp_name: if test("^mcp__") then . elif test("^mcp_") then "mcp__" + .[4:] elif test("^[A-Za-z0-9_-]+__.+") then "mcp__" + . else . end;

. as $raw
| ($raw.hook_event_name // $raw.hookEventName // $raw.agent_action_name // $raw.hookName // $raw.event // "" | tostring) as $ev0
# Cline nests the event's fields under its camelCase name ({preToolUse: {toolName, parameters}}).
| ($raw[($ev0[:1] | ascii_downcase) + $ev0[1:]] | obj) as $nested
| ($raw.tool_info | obj) as $info
# Antigravity: {toolCall: {name, args}}; its MCP calls may go through call_mcp_tool {ServerName, ToolName, Arguments}.
| ($raw.toolCall | obj) as $call
| (first_str($raw.tool_name, $raw.toolName, $raw.tool, $nested.toolName, $nested.tool, $call.name) // "") as $tool0
| ([$raw.tool_input, $raw.toolInput, $raw.toolArgs, $raw.parameters, $nested.parameters, $call.args, $call.args.Arguments] | map(obj) | add // {}) as $args0
| (
    if $ev0 == "beforeShellExecution" or $ev0 == "afterShellExecution" or $ev0 == "pre_run_command" or $ev0 == "post_run_command" then "Bash"
    elif $ev0 == "beforeReadFile" or $ev0 == "pre_read_code" then "Read"
    elif $ev0 == "afterFileEdit" or $ev0 == "pre_write_code" or $ev0 == "post_write_code" then "Edit"
    elif $tool0 == "call_mcp_tool" then "mcp__" + (first_str($call.args.ServerName) // "mcp") + "__" + (first_str($call.args.ToolName) // "tool")
    elif $ev0 == "beforeMCPExecution" or $ev0 == "pre_mcp_tool_use" then "mcp__" + (first_str($raw.mcp_server_name, $raw.server, $info.mcp_server_name, $raw.server_name) // "mcp") + "__" + (first_str($tool0, $info.mcp_tool_name) // "tool")
    else ($tool0 | tool_name | mcp_name) end
  ) as $tool
| ($args0 + (if $ev0 | test("^pre_mcp|^beforeMCP") then ($info.mcp_tool_arguments // $raw.tool_input | obj) else {} end)) as $args
| (first_str($args.file_path, $args.path, $args.target_file, $args.absolute_path, $args.filePath, $args.file, $args.Path,
             $raw.file_path, $info.file_path, ($args.paths // [] | .[0]?)) ) as $file
| (if $tool == "Bash" then first_str(($args.command | command_text), ($args.cmd | command_text), $args.CommandLine, $raw.command, $info.command_line) else null end) as $cmd
| (if ($tool0 | test("^(apply_patch|ApplyPatch)$")) then (first_str($args.command, $args.input, $args.patch, ($args.command | command_text)) // "" | patch_files) else [] end) as $patched
# The workspace root first: Cursor's `cwd` is the folder a shell command runs in, not the project.
| first_str(($raw.workspace_roots // [] | .[0]?), ($raw.workspaceRoots // [] | .[0]?), ($raw.workspacePaths // [] | .[0]?), $raw.workspaceRoot, $raw.cwd) as $cwd
| {
    agent: $agent,
    # Antigravity fires Stop for every end of execution; only a normal turn end (NO_TOOL_CALL) counts.
    hook_event_name: (if $ev0 == "Stop" and ($raw.terminationReason // "NO_TOOL_CALL") != "NO_TOOL_CALL" then "StopOther" else ($ev0 | event_name) end),
    tool_name: $tool,
    tool_input: ($args + (if $file then {file_path: (if ($file | startswith("/")) or $cwd == null then $file else $cwd + "/" + $file end)} else {} end)
                      + (if $cmd then {command: $cmd} else {} end)),
    files: [$patched[] | if startswith("/") or $cwd == null then . else $cwd + "/" + . end],
    stop_hook_active: (($raw.stop_hook_active // $raw.stopHookActive // $raw.continuationActive // false) == true or (($raw.loop_count // 0) > 0)),
    message: first_str($raw.message, $raw.notification_type),
    cwd: $cwd
  }
