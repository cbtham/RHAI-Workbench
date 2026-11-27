#!/bin/sh
# Installed as /usr/local/bin/claude and in place of the Claude Code VS Code extension's bundled binary
# (resources/native-binary/claude), so the terminal and the extension both start Claude Code through it.
#
# It maps the workbench variables of the opencode image to Claude Code's variables, then runs the real binary:
#   RHOAI_MODEL_URL      https://<host>/.../v1  ->  ANTHROPIC_BASE_URL without the trailing /v1
#                                                   (Claude Code adds /v1/messages itself)
#   RHOAI_MODEL_TOKEN    ->  ANTHROPIC_AUTH_TOKEN, sent as "Authorization: Bearer <token>". Without a
#                            token Claude Code stops with "Not logged in", so for a model that needs no
#                            token the wrapper sends the placeholder "none"
#   RHOAI_MODEL_ID       ->  ANTHROPIC_MODEL and every model alias, so background requests (titles,
#                            summaries, subagents) also go to the RHOAI model instead of a Claude model name
#   RHOAI_MODEL_CONTEXT  ->  CLAUDE_CODE_MAX_CONTEXT_TOKENS, 32768 if unset or not a whole number
#
# The fixed settings (effort, telemetry, permissions, ...) are in /etc/claude-code/managed-settings.json.
REAL=/usr/local/libexec/claude-code/claude

if [ -n "${RHOAI_MODEL_URL:-}" ]; then
  url=${RHOAI_MODEL_URL%/}
  ANTHROPIC_BASE_URL=${url%/v1}
  ANTHROPIC_AUTH_TOKEN=${RHOAI_MODEL_TOKEN:-none}
  export ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN
fi

if [ -n "${RHOAI_MODEL_ID:-}" ]; then
  ANTHROPIC_MODEL=$RHOAI_MODEL_ID
  ANTHROPIC_DEFAULT_FABLE_MODEL=$RHOAI_MODEL_ID
  ANTHROPIC_DEFAULT_OPUS_MODEL=$RHOAI_MODEL_ID
  ANTHROPIC_DEFAULT_SONNET_MODEL=$RHOAI_MODEL_ID
  ANTHROPIC_DEFAULT_HAIKU_MODEL=$RHOAI_MODEL_ID
  ANTHROPIC_SMALL_FAST_MODEL=$RHOAI_MODEL_ID
  CLAUDE_CODE_SUBAGENT_MODEL=$RHOAI_MODEL_ID
  export ANTHROPIC_MODEL ANTHROPIC_DEFAULT_FABLE_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL \
    ANTHROPIC_DEFAULT_HAIKU_MODEL ANTHROPIC_SMALL_FAST_MODEL CLAUDE_CODE_SUBAGENT_MODEL
fi

case "${RHOAI_MODEL_CONTEXT:-}" in
  '' | *[!0-9]*) CLAUDE_CODE_MAX_CONTEXT_TOKENS=32768 ;;
  *) CLAUDE_CODE_MAX_CONTEXT_TOKENS=$RHOAI_MODEL_CONTEXT ;;
esac
export CLAUDE_CODE_MAX_CONTEXT_TOKENS

exec "$REAL" "$@"
