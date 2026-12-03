// modular-laravel:plugin
// OpenCode plugin for modular-laravel-backend, written by scripts/install.sh. It runs the plugin's hook
// scripts, copied to <project>/.modular-laravel/scripts, at the moments Claude Code would:
//   - before a tool call: guard.sh and db-guard.sh. A block (exit 2) throws, which stops the call.
//   - after an edit: pint-file.sh (formats the PHP file).
//   - when the session goes idle (end of a turn): quality-gate.sh. On failure the report is sent back to the
//     session as a prompt once, so the agent fixes it; then notify.sh.
//   - when OpenCode asks for permission: notify.sh.
// The default export is both a V1 plugin function and the V1 object form ({ id, server }), so older and newer
// loaders both find it. No static imports; a missing bash/jq or scripts folder lets every call through.
// Not checked against a real OpenCode yet: event names and client.session.prompt follow the plugin docs.
// Delete this file (or run install.sh --uninstall) to remove it.

const GATE_TIMEOUT_MS = 600000;
const GUARD_TIMEOUT_MS = 10000;
const EDIT_TOOLS = new Set(['edit', 'write', 'multiedit', 'patch']);

const str = (x) => (typeof x === 'string' ? x : '');

function copy(x) {
  try { return JSON.parse(JSON.stringify(x ?? {})); } catch { return {}; }
}

// Runs one script with the canonical (Claude Code-shaped) payload on stdin.
async function run(dir, script, payload, timeout) {
  try {
    const { spawn } = await import('node:child_process');
    const { existsSync } = await import('node:fs');
    const file = `${dir}/.modular-laravel/scripts/${script}`;
    if (!existsSync(file)) return { code: 0, out: '', err: '' };
    return await new Promise((resolve) => {
      let out = '';
      let err = '';
      const child = spawn('bash', [file, '--agent', 'opencode'], {
        cwd: dir, env: { ...process.env, CLAUDE_PROJECT_DIR: dir }, stdio: ['pipe', 'pipe', 'pipe']
      });
      const timer = setTimeout(() => { try { child.kill(); } catch { /* gone */ } }, timeout);
      child.stdout.on('data', (d) => { out += d; });
      child.stderr.on('data', (d) => { err += d; });
      child.on('error', () => { clearTimeout(timer); resolve({ code: 0, out: '', err: '' }); });
      child.on('close', (code) => { clearTimeout(timer); resolve({ code: code ?? 0, out, err }); });
      child.stdin.on('error', () => { /* script exited early */ });
      child.stdin.end(JSON.stringify(payload));
    });
  } catch {
    return { code: 0, out: '', err: '' };
  }
}

function hooks(ctx) {
  let dir = '';
  try { dir = str(ctx?.worktree) || str(ctx?.directory) || process.cwd(); } catch { /* no cwd */ }
  const client = ctx?.client;
  const followedUp = new Set(); // sessions whose last turn was our quality-gate follow-up

  const base = { cwd: dir };
  const tool = (name, args, event) => ({ ...base, hook_event_name: event, tool_name: str(name), tool_input: copy(args) });

  return {
    'tool.execute.before': async (input, output) => {
      const payload = tool(input?.tool, output?.args, 'PreToolUse');
      for (const script of ['guard.sh', 'db-guard.sh']) {
        const r = await run(dir, script, payload, GUARD_TIMEOUT_MS);
        // Throwing stops the tool call; OpenCode shows the message to the agent.
        if (r.code === 2) throw new Error(r.err.trim() || `Blocked by modular-laravel-backend (${script}).`);
      }
    },

    'tool.execute.after': async (input, output) => {
      try {
        if (!EDIT_TOOLS.has(str(input?.tool))) return;
        await run(dir, 'pint-file.sh', tool(input?.tool, input?.args ?? output?.metadata?.args ?? {}, 'PostToolUse'), 60000);
      } catch { /* never disturb OpenCode */ }
    },

    event: async (arg) => {
      try {
        const event = arg?.event;
        const type = str(event?.type);
        const props = event?.properties || {};
        const sessionID = str(props.sessionID) || str(props.info?.sessionID) || str(event?.sessionID);

        if (type === 'permission.asked' || type === 'permission.updated') {
          await run(dir, 'notify.sh', { ...base, hook_event_name: 'Notification', message: str(props.title) || 'Waiting for you' }, 10000);
          return;
        }
        if (type !== 'session.idle' || !sessionID) return;

        const again = followedUp.has(sessionID);
        followedUp.delete(sessionID);
        const gate = await run(dir, 'quality-gate.sh', { ...base, hook_event_name: 'Stop', stop_hook_active: again }, GATE_TIMEOUT_MS);
        if (gate.code === 2 && gate.err.trim() && client?.session?.prompt) {
          followedUp.add(sessionID);
          await client.session.prompt({ path: { id: sessionID }, body: { parts: [{ type: 'text', text: gate.err.trim() }] } });
          return;
        }
        await run(dir, 'notify.sh', { ...base, hook_event_name: 'Stop' }, 10000);
      } catch { /* never disturb OpenCode */ }
    }
  };
}

const ModularLaravel = async (ctx) => hooks(ctx);
ModularLaravel.id = 'modular-laravel-backend';
ModularLaravel.server = ModularLaravel;
export default ModularLaravel;
