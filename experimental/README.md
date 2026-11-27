# Experimental: Claude Code instead of opencode

> [!WARNING]
> This folder is an experiment, not a supported configuration. Read [Before you use it](#before-you-use-it) first.

This folder builds the same kind of workbench image as the [main README](../README.md), with Claude Code in place of opencode. It starts from the Red Hat code-server workbench image and adds:

- the Claude Code CLI,
- the Claude Code VS Code extension,
- an admin-managed Claude Code configuration that sends every request to a model served from OpenShift AI.

It answers one question: can Claude Code work against an OpenShift AI model the way opencode does?

**Yes, when Claude Code calls the model's vLLM server directly. Through Models-as-a-Service (MaaS) it also works, but every request takes about a minute longer and MaaS does not count its tokens.**

## Before you use it

- **Anthropic does not support Claude Code with other models.** Claude Code is built for Claude models. Its documentation says: "Anthropic doesn't endorse, maintain, or audit third-party gateway products, and doesn't support routing Claude Code to non-Claude models through any gateway" ([LLM gateway configuration](https://code.claude.com/docs/en/llm-gateway)). Any Claude Code release can change the requests it sends, and nothing guarantees that vLLM keeps accepting them. Test every new version before you ship it.
- **Claude Code is proprietary software.** The CLI and the extension are "© Anthropic PBC. All rights reserved." Their use is subject to Anthropic's terms ([Legal and compliance](https://code.claude.com/docs/en/legal-and-compliance)). Before you build this image, check with your legal team whether you may store Claude Code in your registry and give it to users in a workbench image. opencode, in the main image, is open source.
- **MaaS is not a good fit.** Claude Code uses the Anthropic Messages API (`/v1/messages`). vLLM serves that API, and the MaaS gateway in OpenShift AI 3.5 passes it through, but every request takes about 60 seconds longer, and MaaS token limits and usage do not count Claude Code's tokens ([Through MaaS](#through-maas)). Without MaaS there are no per-user keys, token limits or usage per user.
- **One model was tested:** `qwen38-27b`, served by vLLM 0.24.0 in OpenShift AI 3.5.4 with `--tool-call-parser=qwen3_coder`, `--reasoning-parser=qwen3` and `--max-model-len=92160`, with Claude Code 2.1.326. Other models and parsers can behave differently.

## Results

| | Result |
|---|---|
| `claude -p` with a prompt, with tools (Write, Bash), with subagents | Works |
| Interactive `claude` in the workbench terminal | Works. No sign-in screen. Asks before it edits files or runs commands. |
| Conversations over several turns, with the model's thinking | Works |
| Automatic compaction of long conversations | Works, with `RHOAI_MODEL_CONTEXT` set to the deployment's `--max-model-len` ([Context length](#context-length)) |
| VS Code extension | The CLI works when started the way the extension starts it. The extension's chat panel was not tested in a browser. |
| Connections to other hosts | None seen. Every test ran behind a proxy that refused and logged every connection except the model endpoint, and it logged none. |
| Through MaaS | Works, but every request takes about 60 seconds longer, and MaaS counts none of its tokens ([Through MaaS](#through-maas)) |
| Endpoint with token authentication, as in [Direct Model Inference](../README.md#20-optional-direct-model-inference) | Not tested. The tests called vLLM's service in the model's project without a token ([Security notes](#security-notes)). Claude Code sends the token as `Authorization: Bearer`, the header that token authentication expects. |

## How it differs from the opencode image

| | opencode image ([main README](../README.md)) | This image |
|---|---|---|
| API | OpenAI Chat Completions, `/v1/chat/completions` | Anthropic Messages, `/v1/messages` |
| MaaS | Works, with token limits and usage per user | Slow, and token limits and usage do not count it |
| Credential | Each user's MaaS key, entered once with `/connect`, or `RHOAI_MODEL_TOKEN` | `RHOAI_MODEL_TOKEN` only, a Secret variable of the workbench. Users cannot enter a key in Claude Code. |
| First request of a session | About 7,000 tokens | About 11,000 to 13,000 tokens |
| Smallest workable context length | 16384 | 32768, and the deployment's full `--max-model-len` is better |
| Support from the vendor for OpenShift AI models | Built for any OpenAI-compatible endpoint | Not supported by Anthropic |
| License | Open source | Proprietary |

## What is in the image

| Component | Location | Behavior |
|---|---|---|
| Red Hat code-server workbench image | Base, pinned by digest | Unchanged, as in the main image. The final stage is the Red Hat image plus four `COPY` layers and environment variables, with no `RUN` steps. |
| Claude Code CLI 2.1.326 (linux-x64) | `/usr/local/libexec/claude-code/claude` | Owned by root and read-only for the workbench user. Taken from the extension, and checked against Anthropic's signed release manifest during the build. Updates are disabled. |
| `claude` command | `/usr/local/bin/claude` | [claude-wrapper.sh](claude-wrapper.sh): sets Claude Code's variables from the `RHOAI_MODEL_*` variables, then starts the CLI |
| Claude Code VS Code extension `Anthropic.claude-code` 2.1.326 (linux-x64) | `/usr/lib/code-server/lib/vscode/extensions/` | Built-in extension, for the same reasons as opencode's ([What is in the image](../README.md#what-is-in-the-image)). Its bundled CLI is replaced by the same wrapper, so the extension and the terminal use the same settings. |
| Managed settings | `/etc/claude-code/managed-settings.json`, from [managed-settings.json](managed-settings.json) | Highest precedence. Users and project files cannot override them ([Managed settings](#managed-settings)). |
| Managed memory | `/etc/claude-code/CLAUDE.md`, from [managed-CLAUDE.md](managed-CLAUDE.md) | Tells the model that it is not Claude ([Model identity](#model-identity)) |
| Environment variables | `ENV` in the [Containerfile](Containerfile) | `NODE_EXTRA_CA_CERTS` (cluster CA bundle), `CLAUDE_CODE_SKIP_AUTH_LOGIN` (the extension offers no Anthropic sign-in), `EXTENSIONS_GALLERY`, `RHOAI_MODEL_URL`, `RHOAI_MODEL_ID`, `RHOAI_MODEL_CONTEXT` |

## Configure the model endpoint

The workbench variables have the same names as in the opencode image, and are set the same way: on the workbench ([option A](../README.md#option-a-set-the-endpoint-on-the-workbench)) or built into the image ([option B](../README.md#option-b-build-the-endpoint-into-the-image)). The wrapper turns them into Claude Code's variables each time Claude Code starts:

| Workbench variable | Claude Code variable | Value |
|---|---|---|
| `RHOAI_MODEL_URL` | `ANTHROPIC_BASE_URL` | The model's vLLM endpoint, ending in `/v1`, as for opencode. A MaaS endpoint also works, with the problems in [Through MaaS](#through-maas). The wrapper removes `/v1`, because Claude Code adds `/v1/messages` itself. |
| `RHOAI_MODEL_ID` | `ANTHROPIC_MODEL`, and the model behind every alias (`opus`, `sonnet`, `haiku`, `fable`), background requests and subagents | The model ID that vLLM serves, usually the deployment name ([2.2](../README.md#22-get-the-endpoint-model-id-and-token)) |
| `RHOAI_MODEL_CONTEXT` | `CLAUDE_CODE_MAX_CONTEXT_TOKENS` | The deployment's `--max-model-len`. Default 32768 ([Context length](#context-length)). |
| `RHOAI_MODEL_TOKEN` | `ANTHROPIC_AUTH_TOKEN`, sent as `Authorization: Bearer <token>` | The deployment's token, as a variable of type Secret. If it is not set, the wrapper sends the placeholder `none`, because Claude Code does not start without a credential ("Not logged in"). |

Every model alias points to `RHOAI_MODEL_ID`, so `/model` lists **Default** and four "Custom model" entries that are all the same model, and `--model sonnet` or `--model opus` also uses it. A full model name that the deployment does not serve, for example `--model claude-sonnet-5`, fails with HTTP 404 from vLLM.

`claude -p` prints `[claude-code:unrecognized_model] {"model":"<model ID>",...}` to standard error, because Claude Code does not know the model ID. The message is harmless.

### Context length

Claude Code's first request is larger than opencode's: about 11,000 to 13,000 tokens, mostly the system prompt and the definitions of 12 or 13 tools. Claude Code reserves room for a reply of up to 16384 tokens, and compacts the conversation before it would exceed `RHOAI_MODEL_CONTEXT`:

| `RHOAI_MODEL_CONTEXT` | Result |
|---|---|
| 16384 | Every request fails with "Prompt is too long", before anything is sent |
| 32768 (default) | Works, but Claude Code compacts after about 11,400 tokens, that is after nearly every turn |
| 92160 | Compacts at about 60,000 tokens |

Set `RHOAI_MODEL_CONTEXT` to the deployment's full `--max-model-len`. A value larger than `--max-model-len` makes requests fail with HTTP 400 once the conversation is long enough. As in the opencode image, the value must be a whole number. Otherwise the wrapper uses 32768.

### Managed settings

[managed-settings.json](managed-settings.json) becomes `/etc/claude-code/managed-settings.json`, which Claude Code reads on Linux with the highest precedence ([Managed settings](https://code.claude.com/docs/en/managed-settings)). Its `env` values also override variables set in the workbench or the terminal.

| Setting | Why |
|---|---|
| `CLAUDE_CODE_EFFORT_LEVEL=auto` | Claude Code asks Claude models for an effort level, `high` by default. vLLM passes it to the model's chat template, and the qwen38-27b template rejects `high`: every request fails with HTTP 500 `Unexpected reasoning effort high`. With `auto`, Claude Code sends no effort level, and the model uses its default, as with opencode. The managed value also overrides `/effort` and `--effort`. |
| `CLAUDE_CODE_MAX_OUTPUT_TOKENS=16384` | The longest reply Claude Code asks for, the same as opencode's `limit.output` |
| `CLAUDE_CODE_DISABLE_1M_CONTEXT=1` | A model name with `[1m]` makes Claude Code assume a window of 1,000,000 tokens and ignore `CLAUDE_CODE_MAX_CONTEXT_TOKENS`. It then never compacts, and requests fail once the conversation passes `--max-model-len`. This setting turns that off. |
| `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`, `DISABLE_TELEMETRY`, `DISABLE_ERROR_REPORTING`, `CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY` | No telemetry, error reports, surveys or other calls to Anthropic. A few commands that need Anthropic's services become unavailable, as `/status` lists. |
| `DISABLE_AUTOUPDATER`, `DISABLE_UPDATES`, `DISABLE_INSTALLATION_CHECKS` | The image decides the version. `claude update` and `claude install` are blocked, as Anthropic recommends when you distribute Claude Code yourself ([Disable auto-updates](https://code.claude.com/docs/en/setup#disable-auto-updates)). |
| `CLAUDE_CODE_DISABLE_OFFICIAL_MARKETPLACE_AUTOINSTALL` | Claude Code does not download Anthropic's plugin marketplace |
| `CLAUDE_CODE_IDE_SKIP_AUTO_INSTALL` | The CLI does not try to install the extension, which is already built in |
| `DISABLE_LOGIN_COMMAND`, `DISABLE_LOGOUT_COMMAND` | Removes `/login` and `/logout`, which sign in to Anthropic accounts |
| `permissions.defaultMode: "default"`, `permissions.disableAutoMode: "disable"` | In the tests, Claude Code started in auto mode, which lets it act without asking after a safety check on Anthropic's servers. That check cannot run here, so the image turns auto mode off. Claude Code asks before it edits files or runs commands. Users can still switch to accept-edits or plan mode with Shift+Tab. |

We also tried `availableModels: []` to remove the four "Custom model" entries from `/model`. Claude Code then treats `RHOAI_MODEL_ID` as a model the organization does not allow, shows a warning at every start, and switches to `<model ID>[1m]`. The setting is therefore not used.

### Model identity

Claude Code's system prompt tells the model that it is Claude. Asked which model it is, qwen38-27b sometimes said Claude. [managed-CLAUDE.md](managed-CLAUDE.md), installed as `/etc/claude-code/CLAUDE.md`, tells the model that it is a model served from OpenShift AI, not Claude. With it, the model answered correctly in the tests. Claude Code reads this file in every session, in addition to the user's and the project's `CLAUDE.md` files.

The terminal header shows the model ID followed by "API Usage Billing". That is Claude Code's label for credentials from a variable. Nothing is billed.

## Through MaaS

With `RHOAI_MODEL_URL` set to the model's MaaS endpoint (ending in `/v1`) and `RHOAI_MODEL_TOKEN` set to a MaaS key, Claude Code works, with two problems:

- **About 60 seconds more per request.** The gateway sends the whole reply as fast as vLLM produces it, then keeps the stream open for about 60 seconds before it closes it. Claude Code waits for the stream to close. `claude -p "Reply with one sentence."` took 66 seconds instead of 2, and a task with a file edit and a command (three requests) took 182 seconds instead of 5. An interactive session waits the same way after every step.
- **MaaS does not count the tokens.** The MaaS key is checked, and each request counts as a call, but no tokens are added to the user's token limits or usage. The test compared the gateway's token counter (Limitador's `authorized_hits` for the model's route) before and after each request. A Claude Code request of about 11,600 tokens added 0. An OpenAI Chat Completions request, as opencode sends, added its `usage.total_tokens`. The token limits therefore do not limit Claude Code.

Both problems probably come from the token counting, which looks for `usage.total_tokens`, a field of the OpenAI format. Anthropic Messages responses report `usage.input_tokens` and `usage.output_tokens` instead. Without streaming, the gateway returns HTTP 200 with an empty body. That case matters only if Claude Code falls back to a request without streaming.

Use the model's vLLM endpoint ([Direct Model Inference](../README.md#20-optional-direct-model-inference)) instead, and restrict who can reach it ([Security notes](#security-notes)).

## Build

### 1. Pin the Red Hat base image

As in [step 1.2](../README.md#12-pin-the-red-hat-base-image) of the main README. `BASE_IMAGE` is in this folder's [Containerfile](Containerfile).

### 2. Download the artifacts

Run these commands in this folder:

```bash
CLAUDE_CODE_VERSION=2.1.326
REPO=https://downloads.claude.ai/claude-code-releases
VSX=https://open-vsx.org/api/Anthropic/claude-code/linux-x64/${CLAUDE_CODE_VERSION}/file
mkdir -p artifacts/claude-code artifacts/claude-code-vscode
curl -fL -o artifacts/claude-code/manifest.json     "$REPO/$CLAUDE_CODE_VERSION/manifest.json"
curl -fL -o artifacts/claude-code/manifest.json.sig "$REPO/$CLAUDE_CODE_VERSION/manifest.json.sig"
curl -fL -o artifacts/claude-code/claude-code.asc   https://downloads.claude.ai/keys/claude-code.asc
curl -fL -o "artifacts/claude-code-vscode/Anthropic.claude-code-${CLAUDE_CODE_VERSION}@linux-x64.vsix" \
  "$VSX/Anthropic.claude-code-${CLAUDE_CODE_VERSION}@linux-x64.vsix"
curl -fsSL "$VSX/Anthropic.claude-code-${CLAUDE_CODE_VERSION}@linux-x64.sha256"; echo
sha256sum "artifacts/claude-code-vscode/Anthropic.claude-code-${CLAUDE_CODE_VERSION}@linux-x64.vsix"
```

The last two commands print the checksum that Open VSX publishes for the extension and the checksum of your download. They must match.

The extension contains the CLI binary, so the image takes the CLI from it instead of downloading it a second time. The build checks it:

1. The key file must contain Anthropic's release signing key, fingerprint `31DD DE24 DDFA B679 F42D 7BD2 BAA9 29FF 1A7E CACE`, as published in [Binary integrity and code signing](https://code.claude.com/docs/en/setup#binary-integrity-and-code-signing). The build argument `CLAUDE_CODE_KEY_FINGERPRINT` holds it.
2. `manifest.json` must carry a valid signature from that key, and its version must be `CLAUDE_CODE_VERSION`.
3. The CLI binary in the extension must match the manifest's `linux-x64` checksum.

The signature covers the CLI binary only, not the extension's JavaScript. Review and scan the `.vsix` with your usual process. The artifacts are not committed: `.gitignore` excludes `artifacts/`.

### 3. Build

```bash
podman login registry.redhat.io
podman build --platform linux/amd64 -f Containerfile \
  --build-arg BUILD_COMMIT="$(git rev-parse --short HEAD)" \
  -t registry.example.com/ai/codeserver-claude-code:3.5-claudecode2.1.326-1 .
```

The build arguments are those of the main image ([step 1.5](../README.md#15-build)), with `CLAUDE_CODE_VERSION` and `CLAUDE_CODE_KEY_FINGERPRINT` instead of the opencode versions. To build in OpenShift, use a BuildConfig like [deploy/buildconfig.yaml](../deploy/buildconfig.yaml) with a different name and output image, and start it from this folder: `oc start-build <name> --from-dir=experimental`.

### 4. Push and import

As in steps [1.6](../README.md#16-scan-sign-and-push) and [1.7](../README.md#17-import-into-openshift-ai), with a different ImageStream name, for example `codeserver-claude-code`, and the display name **Code Server + Claude Code (experimental) | CPU | Python 3.12**. Keep it out of the users' image list until your review is done.

### 5. Create a workbench

1. Deploy the model with vLLM as in [step 2.1](../README.md#21-deploy-the-model-with-token-authentication): `--enable-auto-tool-choice`, `--tool-call-parser`, `--reasoning-parser` for reasoning models, and `--max-model-len`.
2. Create a workbench with the image. Under **Environment variables**, add `RHOAI_MODEL_URL` (the model's own endpoint, ending in `/v1`), `RHOAI_MODEL_ID` and `RHOAI_MODEL_CONTEXT` (the `--max-model-len`) as a **Config Map**, and `RHOAI_MODEL_TOKEN` as a **Secret** ([2.2](../README.md#22-get-the-endpoint-model-id-and-token) shows where to find them).
3. Start the workbench, open a terminal and check:

   ```bash
   claude -p "Reply with one sentence."
   claude          # interactive. The first start asks for a color theme and whether you trust the folder.
   ```

In the interactive session, `/status` shows the endpoint, "Enterprise managed settings (file)" under **Setting sources**, and "Auto mode server: Disabled".

## Security notes

- **Control egress.** The managed settings turn off Claude Code's own calls to Anthropic, and the tests saw no connection to any host other than the model endpoint. Claude Code still contains the addresses of Anthropic services, and a user can start it with other variables or settings of their own. The reliable control is network egress: allow workbenches to reach only the model endpoint, with an egress NetworkPolicy, an egress firewall or a proxy.
- **Optional: lock the endpoint.** If the endpoint is fixed for every workbench, as in [option B](../README.md#option-b-build-the-endpoint-into-the-image), add `"allowedProviders": ["customEndpoint"]` to the managed settings, and `ANTHROPIC_BASE_URL` (the endpoint without `/v1`) to their `env`. Claude Code then refuses to use any other provider ([LLM gateway configuration](https://code.claude.com/docs/en/llm-gateway)). Not tested in this experiment.
- **Optional: block bypass mode.** `"permissions": {"disableBypassPermissionsMode": "disable"}` stops users from starting Claude Code with `--dangerously-skip-permissions`. Not tested in this experiment.
- **Check who can reach the model.** Without MaaS, anyone who can reach the model's endpoint and has its token can use the model, without limits. In the test cluster, the vLLM service of a model deployed through MaaS (`<deployment>-kserve-workload-svc.<project>.svc.cluster.local:8000`) answered without a token from other projects, which bypasses MaaS keys and limits. Restrict it with a NetworkPolicy in the model's project.
