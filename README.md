# OpenShift AI code-server workbench with opencode

A custom workbench image for Red Hat OpenShift AI (RHOAI) Self-Managed. It starts from the Red Hat code-server workbench image and adds:

- the opencode CLI,
- the opencode VS Code extension,
- an admin-managed opencode configuration that sends every request to a model served from OpenShift AI, through Models-as-a-Service (MaaS) or directly to the model's inference endpoint ([Direct Model Inference](#20-optional-direct-model-inference)).

The image is not built from scratch. Its final stage is the unmodified Red Hat image plus three `COPY` layers and some environment variables, with no `RUN` steps. Red Hat's packages, start scripts, health probes and user handling stay exactly as Red Hat ships them.

Tested on Red Hat OpenShift AI 3.5.4 on OpenShift Container Platform 4.21.

## How it fits together

1. The platform team deploys a model in OpenShift AI and publishes it through MaaS ([Before you start](#11-before-you-start-publish-the-model-through-models-as-a-service)).
2. The platform team builds this image and imports it into OpenShift AI (steps 1.2 to 1.7). The image contains no endpoint, model or key.
3. Each user creates a MaaS API key, creates a workbench from the image with the environment variables `RHOAI_MODEL_URL` and `RHOAI_MODEL_ID`, and enters the key once in opencode with `/connect` (step 1.8).

The API key belongs to the user's MaaS subscription, so MaaS applies the subscription's access rules and token limits to every opencode request.

Without MaaS, the same image calls the model's inference endpoint directly, with the deployment's token ([Direct Model Inference](#20-optional-direct-model-inference)).

## Configure the model endpoint

opencode takes the endpoint from environment variables. There is no `.env` file and no configuration file to edit. The configuration refers to `{env:RHOAI_MODEL_URL}`, `{env:RHOAI_MODEL_ID}` and `{env:RHOAI_MODEL_CONTEXT}`, and opencode fills in the values when it starts.

| Variable | Value | Where to find it with MaaS |
|---|---|---|
| `RHOAI_MODEL_URL` | OpenAI-compatible base URL. **Must end in `/v1`**, for example `https://<maas-gateway-host>/v1` | **Gen AI studio** → **AI asset endpoints** → **View** in the model's **Endpoints** column: the **External API endpoint**, with `/v1` added |
| `RHOAI_MODEL_ID` | Model ID, for example `publishers/<project>/models/<deployment name>` | **Gen AI studio** → **AI asset endpoints**: the line under the model name. Hover over it to see the full ID, and use all of it. Or list the IDs with the command in [Before you start](#11-before-you-start-publish-the-model-through-models-as-a-service). |
| `RHOAI_MODEL_CONTEXT` | Optional. The model's context length in tokens, a whole number such as `16384` or `65536`. Default `32768`. See [Context length](#context-length). | The `--max-model-len` runtime argument of the model deployment |
| `RHOAI_MODEL_TOKEN` | Optional API key or token. Set it only as a workbench variable of type Secret, never in the image. Users usually enter their key with `/connect` instead. | **Gen AI studio** → **API keys** |

> [!IMPORTANT]
> `RHOAI_MODEL_URL` must end in `/v1`. **AI asset endpoints** shows the gateway address without it, for example `https://<maas-gateway-host>/`. Add `v1` to the end: `https://<maas-gateway-host>/v1`. Without `/v1`, every opencode request fails with HTTP 403.

**The model ID selects the model.** All MaaS models share one endpoint. opencode sends `RHOAI_MODEL_ID` with every request, and MaaS forwards the request to that model if the API key's subscription includes it. To use a different model, give a different model ID: change `RHOAI_MODEL_ID` and restart the workbench. `RHOAI_MODEL_URL` and the saved key stay the same, as long as the key's subscription includes the new model.

[Before you start](#11-before-you-start-publish-the-model-through-models-as-a-service) has more detail on the MaaS values. Without MaaS, [Direct Model Inference](#20-optional-direct-model-inference) shows where to find all three values.

Set the endpoint in one of two places:

| | A: on the workbench (default) | B: built into the image (optional) |
|---|---|---|
| Where | **Environment variables** of the workbench, in the OpenShift AI dashboard | [argfile.conf](argfile.conf), passed to `podman build`, or `buildArgs` in a BuildConfig |
| Set by | Whoever creates or edits the workbench | Platform team |
| Applies to | One workbench | Every workbench that uses the image |
| To swap the endpoint | Edit the variables, then restart the workbench | Edit, rebuild and update the image digest, then users restart their workbenches |
| Typical use | Nothing hardcoded: one image for every model and endpoint | One approved model for everyone, so that users set no variables |

If both are set, the workbench variable wins. Users cannot change the endpoint from inside opencode: the managed configuration has the highest precedence, and its policies block every other provider.

Keys saved with `/connect` keep working after a swap if the new model is on the same MaaS gateway and the user's subscription includes it. Otherwise, users create a key for a subscription that includes it and run `/connect` again.

### Option A: set the endpoint on the workbench

This is the default: the image built in [step 1.5](#15-build) has no endpoint. In the OpenShift AI dashboard, open **Create workbench**, or **Edit workbench** for an existing workbench:

1. Under **Environment variables**, click **Add variable**.
2. Set **Variable type** to **Config Map**. Under **Key / value**, enter `RHOAI_MODEL_URL` and its value, **ending in `/v1`**. Click **Add another key / value pair**, and enter `RHOAI_MODEL_ID` and its value. If the model's `--max-model-len` is not 32768, add `RHOAI_MODEL_CONTEXT` the same way ([Context length](#context-length)). The values are in the table above. Instead of typing them, you can choose **Upload** and upload a copy of [deploy/workbench-model-env.yaml](deploy/workbench-model-env.yaml) with your values. **Upload** accepts a ConfigMap YAML file, not a `.env` file.
3. Optional, to provide the key without `/connect`: click **Add more variables**, set **Variable type** to **Secret**, and add the key `RHOAI_MODEL_TOKEN`. A key saved with `/connect` takes precedence over it.
4. Save the workbench.

The dashboard stores the values as a ConfigMap, and a Secret if you added one, in the project. As the dashboard notes, environment variables are set when the workbench starts. To use another model, change `RHOAI_MODEL_ID` under **Edit workbench**, then stop and start the workbench.

To check which endpoint a workbench uses, run `echo "$RHOAI_MODEL_URL $RHOAI_MODEL_ID"` in its terminal.

### Option B: build the endpoint into the image

Use this to give every workbench the same endpoint, so that users set no variables. A workbench that sets its own variables (option A) still overrides it.

1. In [argfile.conf](argfile.conf), remove the `#` in front of the variables you need and fill in the values. Write one `NAME=value` per line, with no quotes and no spaces around `=`, because podman takes everything after `=` literally:

   ```text
   RHOAI_MODEL_URL=https://maas.apps.example.com/v1
   RHOAI_MODEL_ID=publishers/team-models/models/my-model
   RHOAI_MODEL_CONTEXT=65536
   ```

2. Add `--build-arg-file argfile.conf` to the build command in [step 1.5](#15-build). This podman option needs podman 4.5 or later. Docker has no equivalent, so with Docker, pass each value with `--build-arg NAME=value`. A `--build-arg` also overrides the same variable from the file.
3. Commit `argfile.conf`, so that every image can be traced to the endpoint it was built with. The file holds no secret.

A BuildConfig cannot read `argfile.conf`. Put the same values in `spec.strategy.dockerStrategy.buildArgs` of [deploy/buildconfig.yaml](deploy/buildconfig.yaml) instead.

Anyone who can pull the image can read these values, for example with `podman inspect`. Never put an API key or token in `argfile.conf` or in a build argument.

To swap the endpoint or model, change `argfile.conf`, rebuild and follow [Patch update: new digest on the same tag](#33-patch-update-new-digest-on-the-same-tag). Each workbench uses the new values after its next restart, unless it sets its own variables.

### What users see in opencode

`/models` lists one model under the heading **OpenShift AI**: the model ID, for example `publishers/<project>/models/<deployment name>`. The prompt bar shows the same model ID followed by "OpenShift AI". `opencode models` in a terminal prints `rhoai/<model ID>`. To change the heading, edit `providers.rhoai.name` in `config/opencode.json` and rebuild.

### Context length

opencode needs the model's context length: the most tokens the model accepts in one request, prompt and reply together. For a vLLM deployment, that is its `--max-model-len`. opencode reads it from `RHOAI_MODEL_CONTEXT`, and uses 32768 if the variable is not set. Set the variable like the others, on the workbench (option A) or built into the image (option B), to the deployment's `--max-model-len`:

- **Larger than `--max-model-len`:** requests fail with HTTP 400 `This model's maximum context length is <n> tokens`. For example, a model with `--max-model-len=16384` fails on every request if the variable is not set.
- **Smaller than `--max-model-len`:** works, but opencode summarizes the conversation (compaction) earlier than it needs to.

opencode asks for replies of up to 16384 tokens, and for fewer when the conversation leaves less room, so a request never needs more than the context length. It compacts the conversation when it reaches about:

| `RHOAI_MODEL_CONTEXT` | Compaction at about |
|---|---|
| 16384 | 13,900 tokens |
| 32768 (default) | 16,800 tokens |
| 65536 | 49,500 tokens |

The first request of a session is already about 7,000 tokens, so 16384 is the practical minimum. Use 32768 or more if GPU memory allows.

The value must be a whole number, with no commas or units. Otherwise opencode ignores it and uses 32768. The variable is read in a file of its own, `/etc/opencode/opencode.jsonc`, so that a bad value cannot disable the policies in `/etc/opencode/opencode.json`.

### Model settings that are not variables

These are set in `config/opencode.json`, so changing them needs a rebuild:

- **`limit.output`** (16384): the longest reply opencode asks for.
- **`limit.context`** (32768): the context length when `RHOAI_MODEL_CONTEXT` is not set.
- **Several models in `/models`**: add one entry per model ID under `providers.rhoai.models`. On the shared MaaS endpoint, all models use the same URL and key, as long as the user's subscription includes them.

## What is in the image

| Component | Location | Behavior |
|---|---|---|
| Red Hat code-server workbench image | Base, pinned by digest | Unchanged: Python 3.12, code-server 4.112 (VS Code 1.112), nginx and the Red Hat start scripts |
| opencode CLI 2.4.1 | `/usr/local/bin/opencode` | Owned by root and read-only for the workbench user. Self-update is disabled. |
| opencode VS Code extension `sst-dev.opencode` 1.0.0 | `/usr/lib/code-server/lib/vscode/extensions/` | Built-in extension: present in every workbench, cannot be uninstalled, replaced when the image changes |
| Managed opencode configuration | `/etc/opencode/opencode.json` and `opencode.jsonc` | Highest precedence. Users and project files cannot override its policies. |
| Environment variables | `ENV` in the `Containerfile` | `NODE_EXTRA_CA_CERTS` (cluster CA bundle), `OPENCODE_DISABLE_AUTOUPDATE`, `OPENCODE_DISABLE_MODELS_FETCH`, `OPENCODE_DISABLE_FREE_MODELS`, `EXTENSIONS_GALLERY`, `RHOAI_MODEL_URL`, `RHOAI_MODEL_ID`, `RHOAI_MODEL_CONTEXT` |

**Why the built-in extension directory.** The Red Hat image installs its own extensions (Python, Jupyter) into `/opt/app-root/extensions-temp`. Its start script copies them into the user's persistent volume ([run-code-server.sh](https://github.com/red-hat-data-services/notebooks/blob/rhoai-3.5/codeserver/ubi9-python-3.12/run-code-server.sh)). From then on they are user extensions: users can remove or update them, and the copy on the volume decides which version runs. Extensions in the built-in directory are read from the image at every start. The version you ship is the version that runs, including on existing volumes.

Nothing is added under `/opt/app-root/src`. That directory is `$HOME`, and the persistent volume mounted there hides anything the image puts in it, as Red Hat's guidelines warn.

## 1.0 Workbench using MaaS endpoint

Publish the model through MaaS, build and import the image (steps 1.2 to 1.7), then create workbenches that use the MaaS endpoint with each user's own API key (steps 1.8 and 1.9). Without MaaS, follow steps 1.2 to 1.7, then [Direct Model Inference](#20-optional-direct-model-inference).

### 1.1 Before you start: publish the model through Models-as-a-Service

opencode works with any OpenAI-compatible endpoint. MaaS is the simplest way to give every user their own key, with access rules and token limits. Do this once per model, as described in [Govern LLM access with Models-as-a-Service](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/govern_llm_access_with_models-as-a-service/deploy-and-manage-models-as-a-service):

1. Deploy the model from **Projects** → your project → **Deployments** → **Deploy model**, with the deployment method **LLM inference service**. Only this type can be published through MaaS.
2. Under **Advanced settings**, add the vLLM runtime arguments that opencode needs:

   | Argument | Why |
   |---|---|
   | `--enable-auto-tool-choice` and `--tool-call-parser=<parser>` | opencode sends tool definitions with every request. Without these arguments, vLLM rejects the request with HTTP 400. Use the tool-call parser that vLLM documents for your model family. |
   | `--reasoning-parser=<parser>` | For reasoning models. Without it, the model's thinking text appears in opencode's replies. |
   | `--max-model-len=<tokens>` | The first request of a session is already about 5,000 to 7,000 tokens (system prompt, tool definitions and the task), and the conversation grows with every step. Use 32768 or more if GPU memory allows. 16384 is the practical minimum. If the value is not 32768, workbenches must set `RHOAI_MODEL_CONTEXT` to the same number ([Context length](#context-length)). |

3. Also under **Advanced settings**, check **Publish as MaaS**.
4. Under **Settings** → **MaaS governance** → **Subscriptions**, create a subscription with the user groups, the model and a token limit. Keep **Create authorization policy** checked. MaaS serves a model only when both a subscription and an authorization policy include it.

**Size token limits for an agent.** Every opencode step sends the whole conversation again, so one task can use tens of thousands of tokens in a minute. With a limit of 10,000 tokens per minute, opencode receives HTTP 429 after one or two steps and keeps retrying, which looks like a hang. Allow several steps per minute for each user, and cap total use with a longer window, such as hours or days.

Write down the values for the workbench environment variables (step 1.8):

- **Endpoint:** all MaaS models share one OpenAI-compatible endpoint, `https://<maas-gateway-host>/v1`. In the OpenShift AI dashboard, open **Gen AI studio** → **AI asset endpoints**, select the project, and click **View** in the model's **Endpoints** column. Copy the **External API endpoint** and add `/v1` if it does not end with it: the dashboard shows the gateway address, for example `https://<maas-gateway-host>/`, and without `/v1` MaaS rejects opencode's requests with HTTP 403. You can also get the endpoint with `oc`:

  ```bash
  echo "https://$(oc get gateway maas-default-gateway -n openshift-ingress \
    -o jsonpath='{.spec.listeners[0].hostname}')/v1"
  ```

- **Model ID:** the model's MaaS ID. For a model deployed in OpenShift AI, it is `publishers/<project>/models/<deployment name>`. **AI asset endpoints** shows it under the model name. Hover over it to see the full ID. To list the IDs that an API key (step 1.8) may use:

  ```bash
  read -rsp 'API key: ' MAAS_KEY; echo
  curl -s -H "Authorization: Bearer $MAAS_KEY" https://<maas-gateway-host>/v1/models \
    | python3 -c 'import json, sys; print("\n".join(m["id"] for m in json.load(sys.stdin)["data"]))'
  ```

  This prints one model ID per line, and also works in a workbench terminal. Use the full ID, for example `publishers/<project>/models/<deployment name>`, not only the deployment name.

- **Context length:** the `--max-model-len` runtime argument from the list above. Users set it as `RHOAI_MODEL_CONTEXT` only if it is not 32768 ([Context length](#context-length)).

The older per-model URL, `https://<maas-gateway-host>/<project>/<deployment name>/v1`, also works. With it, the model ID is the short deployment name.

### 1.2 Pin the Red Hat base image

On the cluster, list the images behind the Red Hat code-server workbench:

```bash
oc get imagestream code-server-notebook -n redhat-ods-applications \
  -o jsonpath='{range .spec.tags[*]}{.name}{"  "}{.from.name}{"\n"}{end}'
```

Take the tag of your RHOAI release, the one annotated `opendatahub.io/workbench-image-recommended: "true"`. Set `BASE_IMAGE` in the `Containerfile` to its `registry.redhat.io/...@sha256:...` reference. Your image then starts from exactly the image Red Hat ships for this release.

### 1.3 Download the artifacts

Download the versions you have approved:

```bash
OPENCODE_VERSION=2.4.1
OPENCODE_EXT_VERSION=1.0.0
mkdir -p artifacts/opencode-cli artifacts/opencode-vscode
curl -fL -o artifacts/opencode-cli/opencode-linux-x64.tar.gz \
  "https://github.com/anomalyco/opencode/releases/download/v${OPENCODE_VERSION}/opencode-linux-x64.tar.gz"
curl -fL -o "artifacts/opencode-vscode/sst-dev.opencode-${OPENCODE_EXT_VERSION}.vsix" \
  "https://open-vsx.org/api/sst-dev/opencode/${OPENCODE_EXT_VERSION}/file/sst-dev.opencode-${OPENCODE_EXT_VERSION}.vsix"
```

Review and scan the files with your usual process before you build.

The artifacts are not committed (see `.gitignore`): the CLI archive is larger than GitHub's 100 MB file limit. If your process requires it, keep the approved files in your internal artifact repository. The build stops if the extension is not compatible with the code-server version in the base image. Red Hat downloads the extensions in its own image from the same Open VSX URL format ([Extensions.md](https://github.com/red-hat-data-services/notebooks/blob/rhoai-3.5/codeserver/Extensions.md)).

### 1.4 Review the opencode configuration

`config/opencode.json` becomes `/etc/opencode/opencode.json`, and `config/opencode.jsonc`, which only sets the context length, becomes `/etc/opencode/opencode.jsonc`. That is the managed configuration that opencode reads on Linux with the highest precedence ([Enterprise](https://opencode.ai/docs/enterprise/), [Config](https://opencode.ai/docs/config/)). The configuration:

- Defines one provider, `rhoai`, named "OpenShift AI", with opencode's built-in OpenAI-compatible client, so nothing is downloaded at runtime. The base URL, model ID and context length come from the environment variables `RHOAI_MODEL_URL`, `RHOAI_MODEL_ID` and `RHOAI_MODEL_CONTEXT`, set on the workbench or built into the image ([Configure the model endpoint](#configure-the-model-endpoint)).
- Takes the API key from the user. Each user enters their own key once with `/connect` (step 1.8), and opencode saves it on the workbench's persistent volume. A `RHOAI_MODEL_TOKEN` environment variable also works, for example for automation. A key saved with `/connect` takes precedence over it.
- Sets policies that deny every other provider (`provider.use`) and web search (`websearch.use`). Connecting integrations and accounts (`integration.connect`) is denied for everything except `rhoai`, so `/connect` offers only "OpenShift AI". Users can enter their key but cannot connect other providers or services.
- Sets `"share": "disabled"`, so sessions cannot be published as share links, and `"update": "disable"`.

The `Containerfile` adds `OPENCODE_DISABLE_AUTOUPDATE` (no self-update), `OPENCODE_DISABLE_MODELS_FETCH` (no model catalogue download from models.dev) and `OPENCODE_DISABLE_FREE_MODELS` (no free hosted models).

`limit.output` (16384) is the longest reply opencode asks for, and `limit.context` (32768) is the context length when `RHOAI_MODEL_CONTEXT` is not set ([Context length](#context-length)). You can also ship shared agents, commands and skills under `/etc/opencode/` (see Locations in the [Config](https://opencode.ai/docs/config/) docs).

### 1.5 Build

By default, the image has no endpoint: each workbench sets it ([option A](#option-a-set-the-endpoint-on-the-workbench)). To build one in instead ([option B](#option-b-build-the-endpoint-into-the-image)), fill in `argfile.conf` and add `--build-arg-file argfile.conf` to this command.

```bash
podman login registry.redhat.io
podman build --platform linux/amd64 -f Containerfile \
  --build-arg BUILD_COMMIT="$(git rev-parse --short HEAD)" \
  -t registry.example.com/ai/codeserver-opencode:3.5-opencode2.4.1-1 .
```

| Build argument | Default | Purpose |
|---|---|---|
| `BASE_IMAGE` | RHOAI 3.5.4 code-server image, by digest | Red Hat base image (step 1.2) |
| `OPENCODE_VERSION` | `2.4.1` | Image label. Must match the vendored CLI, whose version is printed in the build log. |
| `OPENCODE_EXT_VERSION` | `1.0.0` | Version of the vendored `.vsix` |
| `RHOAI_MODEL_URL`, `RHOAI_MODEL_ID` | empty | Optional endpoint and model built into the image, usually set in `argfile.conf` ([option B](#option-b-build-the-endpoint-into-the-image)). Leave empty to set them on each workbench ([option A](#option-a-set-the-endpoint-on-the-workbench)). Never pass an API key or token as a build argument. |
| `EXTENSIONS_GALLERY` | `{}` | Extension marketplace for users: `{}` for none, `""` for the public Open VSX, or the JSON of an internal Open VSX mirror |
| `BUILD_COMMIT`, `IMAGE_VENDOR` | empty, `Internal build` | Image labels for traceability |

Give every build a new tag that you never reuse, for example `<RHOAI release>-opencode<version>-<build number>`. Import the image by digest.

The build runs no `dnf` commands. Red Hat's procedure notes that `dnf install` in a custom image requires active RHEL AI 3 and Red Hat Enterprise Linux EUS subscriptions. This build only needs a login to registry.redhat.io to pull the base image.

To build inside OpenShift instead, the BuildConfig alternative in Red Hat's procedure, use [deploy/buildconfig.yaml](deploy/buildconfig.yaml). The build pod pulls the Red Hat base image with the cluster's global pull secret. Put build arguments in `spec.strategy.dockerStrategy.buildArgs`, because `oc start-build --build-arg` is ignored for binary builds.

### 1.6 Scan, sign and push

```bash
podman push --digestfile digest.txt registry.example.com/ai/codeserver-opencode:3.5-opencode2.4.1-1
cat digest.txt
```

Scan and sign the image with your usual tools before you import it, for example `roxctl image scan` if you use Red Hat Advanced Cluster Security. Red Hat publishes the health index and known CVEs of every build of the base image in the Red Hat Ecosystem Catalog ([code-server workbench image](https://catalog.redhat.com/en/software/containers/rhoai/odh-workbench-codeserver-datascience-cpu-py312-rhel9/688d13b8101e534d17cda263)). Compare your scan results with it to separate findings in the Red Hat base from findings in the added content.

### 1.7 Import into OpenShift AI

Use either method:

- **YAML (recommended):** replace `REGISTRY/REPO`, `DIGEST` and `GIT_COMMIT` in [deploy/imagestream.yaml](deploy/imagestream.yaml), then run `oc apply -f deploy/imagestream.yaml`. This follows Red Hat's ImageStream CRD procedure, with the labels and policies that the dashboard sets when it imports an image. It creates tag `3.5` with the version annotations that [updates](#30-maintenance-update-patching) use.
- **Dashboard:** click **Settings** → **Environment setup** → **Workbench images** → **Import new image**, as described in Red Hat's procedure "Import a custom workbench image". For the image location, use the digest reference `registry.example.com/ai/codeserver-opencode@sha256:<digest>`. Under software, list Python v3.12, code-server 4.112 and opencode 2.4.1.

YAML is recommended because of updates. After an image is imported, the dashboard cannot change its location: the field is read-only when you edit the image ([ManageBYONImageModal.tsx](https://github.com/red-hat-data-services/odh-dashboard/blob/rhoai-3.5/frontend/src/pages/BYONImages/BYONImageModal/ManageBYONImageModal.tsx#L155-L158), RHOAI 3.5 branch). Updating through the dashboard alone therefore adds a new entry to the image list for every update, and users must move each workbench to it.

If your registry requires authentication, a cluster administrator adds its credentials to the cluster's global pull secret, `pull-secret` in the `openshift-config` namespace. The OpenShift procedure is [Update the global cluster pull secret](https://docs.redhat.com/en/documentation/openshift_container_platform/4.21/html/images/managing-images#images-update-global-pull-secret_using-image-pull-secrets). Its steps for `additional-pull-secret` apply only to hosted control planes.

```bash
oc get secret/pull-secret -n openshift-config \
  --template='{{index .data ".dockerconfigjson" | base64decode}}' > pull-secret.json
oc registry login --registry=registry.example.com \
  --auth-basic='<robot account>:<token>' --to=pull-secret.json
oc set data secret/pull-secret -n openshift-config \
  --from-file=.dockerconfigjson=pull-secret.json
rm pull-secret.json
```

The change rolls out to every node, which can take some time. OpenShift uses the global pull secret to import the image into the ImageStream, to serve it from the internal registry and to pull it on the nodes.

### 1.8 Create a workbench and connect opencode

Each user does this:

1. Create an API key: **Gen AI studio** → **API keys** → **Create API key**. Choose your subscription and an expiration, then copy the key. It starts with `sk-oai-` and is shown only once.
2. In a data science project, create a workbench with the image **Code Server + opencode | CPU | Python 3.12**, version `3.5`. Under **Environment variables**, add `RHOAI_MODEL_URL` (ending in `/v1`) and `RHOAI_MODEL_ID` as a Config Map, with the endpoint and model ID from your platform team, and `RHOAI_MODEL_CONTEXT` if they give you a context length other than 32768 ([option A](#option-a-set-the-endpoint-on-the-workbench)). Skip this if the endpoint is built into the image ([option B](#option-b-build-the-endpoint-into-the-image)).
3. Open the workbench and start opencode: open a terminal and run `opencode`, or click the opencode button in the editor title bar.
4. Type `/connect`, choose **OpenShift AI** and paste the API key. Or run `opencode auth login rhoai` in a terminal, which shows the same prompt.

opencode saves the key in its database on the workbench's persistent volume (`~/.local/share/opencode/opencode.db`). The key survives restarts and image updates, so each workbench needs it only once. As with a Secret in the project, anyone with edit access to the project can read it.

When the key expires or is revoked, opencode reports HTTP 401. Create a new key and run `/connect` again. The new key works at once, without a restart. `opencode auth logout rhoai` removes a saved key.

### 1.9 Check it in the workbench terminal

```bash
opencode models                          # expect exactly one entry: rhoai/<model ID>
opencode auth list                       # after /connect: "OpenShift AI ... stored"
opencode run "Reply with one sentence."
```

In code-server, search the Extensions view for `@builtin opencode` to see the extension.

Check the health endpoint that the Gateway API routing uses ([Migrate custom workbench images to the Kubernetes Gateway API](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/managing_resources/introducing-kubernetes-gateway-api_resource-mgmt)):

```bash
curl -sI "http://localhost:8888${NB_PREFIX}/api" | head -1
# HTTP/1.1 302: redirect to ${NB_PREFIX}/codeserver/healthz/
curl -sL -o /dev/null -w '%{http_code}\n' "http://localhost:8888${NB_PREFIX}/api"
# 200
```

The redirect comes from Red Hat's NGINX configuration in the base image and follows the NGINX example in that chapter. The chapter's verification step expects `curl -I` to return 200. `curl -I` does not follow redirects, so on Red Hat's code-server image it shows the 302 instead. Kubernetes probes count a redirect as success, and the workbench passes them.

## 2.0 (Optional) Direct Model Inference

Use this when the cluster has no AI gateway or MaaS. opencode then calls the model's own inference endpoint, with a token of the model deployment. The image is the same: build and import it with [steps 1.2 to 1.7](#12-pin-the-red-hat-base-image), and set the same variables on the workbench. Only the values differ:

| | MaaS endpoint | Direct inference |
|---|---|---|
| `RHOAI_MODEL_URL` | One gateway endpoint for all models | One endpoint for each model deployment |
| `RHOAI_MODEL_ID` | `publishers/<project>/models/<deployment name>` | The deployment name |
| Credential | Each user's own API key, with an expiration, entered with `/connect` | A token of the deployment, set as the Secret variable `RHOAI_MODEL_TOKEN`. Shared by everyone who has it, and does not expire. |
| Access rules, token limits and usage per user | Yes, from subscriptions | No |

Red Hat describes where to find the endpoint and the token in [Making inference requests to deployed models](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/deploying_models/making_inference_requests_to_deployed_models).

### 2.1 Deploy the model with token authentication

In the OpenShift AI dashboard, open **Projects** → your project → **Deployments** → **Deploy model**, and deploy the model with a vLLM serving runtime, for example **vLLM NVIDIA GPU ServingRuntime for KServe**:

- Add the vLLM runtime arguments that opencode needs: `--enable-auto-tool-choice` and `--tool-call-parser=<parser>`, `--reasoning-parser=<parser>` for reasoning models, and `--max-model-len=<tokens>`. [Before you start](#11-before-you-start-publish-the-model-through-models-as-a-service) explains each one.
- Check **Require token authentication**. Each **Service account name** gets its own token. To give teams separate tokens that you can revoke one at a time, click **Add a service account** for each team.
- Check **Make model deployment available through an external route** only if clients outside the cluster need the model. Workbenches on the same cluster use the internal endpoint.

### 2.2 Get the endpoint, model ID and token

On the project's **Deployments** tab, wait until the model is running, then write down three values:

- **Endpoint:** in the **Inference endpoints** column, click **Internal endpoint** or **Internal and external endpoint**. Copy the **Internal** URL, `https://<deployment name>-predictor.<project>.svc.cluster.local:8443`, and add `/v1`. A workbench on another cluster uses the **External** URL plus `/v1` instead.
- **Token:** expand the model's row. Under **Token authentication**, copy the **Token secret** of the token you want to use.
- **Model ID:** the deployment name. The vLLM serving runtime starts vLLM with `--served-model-name={{.Name}}`, so the model ID is the name of the deployment resource, which can differ from its display name. To check it:

  ```bash
  read -rsp 'Token: ' MODEL_TOKEN; echo
  curl -s -H "Authorization: Bearer $MODEL_TOKEN" https://<inference endpoint>/v1/models \
    | python3 -c 'import json, sys; [print(m["id"], m.get("max_model_len")) for m in json.load(sys.stdin)["data"]]'
  ```

  This prints the model ID and the model's context length, for example `my-model 32768`. If the context length is not 32768, set it as `RHOAI_MODEL_CONTEXT` in step 2.3. The command also works in a workbench terminal.

> [!IMPORTANT]
> `RHOAI_MODEL_URL` must end in `/v1`. The **Inference endpoints** column shows the URL without it. Without `/v1`, every opencode request fails with HTTP 404.

The internal endpoint has a certificate from the OpenShift service CA. OpenShift AI includes that CA in the workbench CA bundle, which opencode trusts through `NODE_EXTRA_CA_CERTS`, so no certificate setup is needed. If NetworkPolicies in the model's project block traffic from other projects, allow the workbench's project, or use the external endpoint.

### 2.3 Create the workbench

1. Create a workbench with the image **Code Server + opencode | CPU | Python 3.12**. Under **Environment variables**, add `RHOAI_MODEL_URL` (ending in `/v1`) and `RHOAI_MODEL_ID` as a **Config Map**, and `RHOAI_MODEL_CONTEXT` if the context length from step 2.2 is not 32768, as in [option A](#option-a-set-the-endpoint-on-the-workbench). Or upload a copy of [deploy/workbench-model-env.yaml](deploy/workbench-model-env.yaml) with your values.
2. Click **Add more variables**, set **Variable type** to **Secret**, and add the key `RHOAI_MODEL_TOKEN` with the token.
3. Start the workbench, open a terminal and check the connection:

   ```bash
   opencode models                          # expect exactly one entry: rhoai/<deployment name>
   opencode run "Reply with one sentence."
   ```

Users do not run `/connect`. A key saved with `/connect` takes precedence over `RHOAI_MODEL_TOKEN`, so if the workbench used MaaS before, remove the saved key with `opencode auth logout rhoai`.

To use another model, change the endpoint, model ID and token under **Edit workbench**, because each deployment has its own, and `RHOAI_MODEL_CONTEXT` if the context length differs. Then stop and start the workbench.

**The token is a shared credential.** Anyone who has it can call the model, without token limits or usage per user, until you remove its service account from the deployment. Anyone with edit access to the workbench's project can read the Secret. Give each team its own token (step 2.1). Use MaaS when every user needs their own key and limits.

## 3.0 Maintenance, Update, Patching

### 3.1 Only the image changes what runs

Users cannot update or replace any of the components:

- **opencode CLI:** self-update is off (`OPENCODE_DISABLE_AUTOUPDATE=true` and `"update": "disable"`). The binary is owned by root and the workbench user cannot write to it.
- **opencode extension:** it is built-in, so it cannot be uninstalled, and a new image replaces it in every workbench.
- **Other extensions:** `EXTENSIONS_GALLERY={}` turns off the extension marketplace, so users cannot install or update extensions from the internet. The Red Hat start script also writes `"extensions.autoUpdate": false` and `"extensions.autoCheckUpdates": false` into each new user's settings and starts code-server with `--disable-update-check`.
- **What persists:** the workbench's persistent volume, mounted at `/opt/app-root/src`, keeps the user's files, VS Code settings, opencode sessions and the API key saved with `/connect` across image updates. Everything else comes from the image.

### 3.2 Types of update

| Change | Rebuild | What you edit | ImageStream change | When users get it |
|---|---|---|---|---|
| Red Hat fixes to the base image (RHOAI z-stream upgrade, for example 3.5.4 to 3.5.5) | Yes | `BASE_IMAGE` | New digest on the existing tag `3.5` | Next workbench restart |
| New RHOAI minor release (for example 3.5 to 3.6) | Yes | `BASE_IMAGE`, to the digest of Red Hat's new tag | New tag `3.6`, marked recommended. `3.5` is no longer recommended. | When the user selects the new version |
| opencode CLI or extension version | Yes | Artifacts, `OPENCODE_VERSION`, `OPENCODE_EXT_VERSION` | New digest on the current tag, or a new tag if users should opt in | Next restart, or when selected |
| opencode configuration (providers, policies) | Yes | `config/opencode.json` | New digest on the current tag | Next restart |
| Endpoint or model built into the image | Yes | `argfile.conf`, or `buildArgs` in the BuildConfig ([option B](#option-b-build-the-endpoint-into-the-image)) | New digest on the current tag | Next restart |
| A user's API key (expired, revoked, or for another subscription) | No | The user runs `/connect` with a new key | None | At once |
| Endpoint, model or token of a workbench | No | Workbench environment variables ([option A](#option-a-set-the-endpoint-on-the-workbench)) | None | Next restart |
| Rollback | No | Nothing | Previous digest back on the tag | Next restart |

**Why a restart picks up a new digest.** The dashboard stores each workbench's image as an ImageStream tag reference, `image-registry.openshift-image-registry.svc:5000/redhat-ods-applications/codeserver-opencode:3.5`, with `imagePullPolicy: Always`. Every start resolves the tag again. A running workbench keeps its image until it is stopped. On clusters without the internal image registry, the OpenShift AI notebook webhook resolves the tag to its current digest whenever a workbench is created, stopped or started, so the result is the same ([notebook webhook, RHOAI 3.5](https://github.com/red-hat-data-services/kubeflow/blob/rhoai-3.5/components/odh-notebook-controller/controllers/notebook_mutating_webhook.go#L391-L397)).

### 3.3 Patch update: new digest on the same tag

1. Update the inputs listed in the table and commit.
2. Build, scan, sign and push with a new tag, for example `3.5-opencode2.4.1-2`, and note the digest.
3. In `deploy/imagestream.yaml`, replace the digest and `GIT_COMMIT`, plus the versions in `notebook-software` if they changed. Then apply it and confirm the change:

   ```bash
   oc apply -f deploy/imagestream.yaml
   oc get istag codeserver-opencode:3.5 -n redhat-ods-applications \
     -o jsonpath='{.image.dockerImageReference}{"\n"}'
   ```

4. Ask users to stop and start their workbenches. To list running workbenches and the digests they use:

   ```bash
   oc get pods -A -l notebook-name \
     -o jsonpath='{range .items[*]}{.metadata.namespace}/{.metadata.name}{"  "}{.status.containerStatuses[*].imageID}{"\n"}{end}' \
     | grep codeserver-opencode
   ```

### 3.4 New version: new tag that users opt into

Add a tag and move the recommended flag. Keep the old tag so that existing workbenches keep working:

```yaml
  tags:
    - name: "3.6"
      annotations:
        opendatahub.io/notebook-software: '[{"name":"Python","version":"v3.12","visible":true},{"name":"code-server","version":"<version>","visible":true},{"name":"opencode","version":"<version>","visible":true}]'
        opendatahub.io/notebook-python-dependencies: "[]"
        opendatahub.io/notebook-build-commit: "<commit>"
        opendatahub.io/workbench-image-recommended: "true"
      from:
        kind: DockerImage
        name: registry.example.com/ai/codeserver-opencode@sha256:<new digest>
      importPolicy:
        importMode: Legacy
      referencePolicy:
        type: Source
    - name: "3.5"
      annotations:
        # ...unchanged...
        opendatahub.io/workbench-image-recommended: "false"
      # ...unchanged...
```

Mark only one tag as recommended: it is the default version for new workbenches. Users move an existing workbench to the new version under **Edit workbench** by choosing it in the version list ([Update a project workbench](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/working_on_projects/using-project-workbenches_projects#updating-a-project-workbench_projects)).

When no workbench uses an old tag any more, remove it, or retire it the way Red Hat retires its oldest code-server tag: add the annotation `opendatahub.io/image-tag-outdated: "true"`. The 3.5 dashboard then leaves the tag out of the version list ([spawnerUtils.ts](https://github.com/red-hat-data-services/odh-dashboard/blob/rhoai-3.5/frontend/src/pages/projects/screens/spawner/spawnerUtils.ts#L197-L210)). The dashboard treats any value of this annotation as outdated, so never set it to `"false"`. The annotation is not in the product documentation. For Red Hat's own images, the [Supported Configurations](https://access.redhat.com/articles/rhoai-supported-configs) article says that legacy versions "include a label that indicates the image is out-of-date".

**Why rebase on every new RHOAI release.** Red Hat changes the workbench runtime between releases. For example, OpenShift AI 3 moved workbench routing to the Kubernetes Gateway API, which changed the requirements for custom images ([Migrate custom workbench images to the Kubernetes Gateway API](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/managing_resources/introducing-kubernetes-gateway-api_resource-mgmt)). Red Hat IT had to patch the NGINX configuration of more than 50 custom VS Code and RStudio images ([Red Hat Developer](https://developers.redhat.com/articles/2026/08/07/upgrade-openshift-ai-faster-using-ai-coding-assistant)). This image keeps Red Hat's start scripts and NGINX configuration, so rebasing it on Red Hat's image for the new release brings such changes with it.

### 3.5 Rollback

Put the previous digest back on the tag with `oc apply`, then restart the affected workbenches. Test a rollback before you depend on it: a newer opencode may change the session data it keeps on the persistent volume.

### 3.6 Knowing when to rebuild

- After every RHOAI upgrade, compare Red Hat's digest with `BASE_IMAGE`:

  ```bash
  oc get imagestream code-server-notebook -n redhat-ods-applications \
    -o jsonpath='{.spec.tags[?(@.name=="3.5")].from.name}{"\n"}'
  ```

- Check the base image in the [Red Hat Ecosystem Catalog](https://catalog.redhat.com/en/software/containers/rhoai/odh-workbench-codeserver-datascience-cpu-py312-rhel9/688d13b8101e534d17cda263). It lists every published build, with tags `vX.Y`, `vX.Y.Z` and `vX.Y.Z-<build>`, and the health index and CVEs of each. Rebuild on a newer build when it fixes vulnerabilities that matter to you. Red Hat's [guidelines for custom images](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/managing_openshift_ai/creating-custom-workbench-images#creating-a-custom-image-from-your-own-image_custom-images) recommend pointing to a newer version of the base image rather than running `dnf update` on an older one. `dnf update` also requires active RHEL AI 3 and Red Hat Enterprise Linux EUS subscriptions.
- Plan a rebase on a new minor version about every six months. Red Hat adds a major version of its workbench images about every six months and supports each one for at least a year ([Supported Configurations](https://access.redhat.com/articles/rhoai-supported-configs)).
- Follow the [opencode releases](https://github.com/anomalyco/opencode/releases) and the [extension on Open VSX](https://open-vsx.org/extension/sst-dev/opencode). Test the CLI and the extension together.
- To automate, run the build, scan, push and ImageStream update as a pipeline, for example with OpenShift Pipelines. Trigger it on a schedule or when Red Hat's digest changes, and add an approval step before the ImageStream update.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `opencode run` fails with `Cannot initialize rhoai/: ... requires an endpoint baseURL` | The workbench does not set `RHOAI_MODEL_URL` and `RHOAI_MODEL_ID`, and the image has none built in. Add them to the workbench's environment variables ([option A](#option-a-set-the-endpoint-on-the-workbench)), then stop and start the workbench. |
| `Error: Provider request failed with HTTP 401` | No API key is saved, or the key has expired or been revoked. `opencode auth list` shows whether a key is saved. Create a new key and run `/connect`. If you use environment variables, check the `RHOAI_MODEL_TOKEN` Secret. With [direct inference](#20-optional-direct-model-inference), it must hold a current token of that deployment, and no key from an earlier MaaS setup may be saved: remove one with `opencode auth logout rhoai`. |
| HTTP 403 from the endpoint | `RHOAI_MODEL_URL` must end in `/v1`. The External API endpoint that **AI asset endpoints** shows is the gateway address without it. Fix the variable, then stop and start the workbench. |
| HTTP 404 from the endpoint | The endpoint does not know the model ID. On the shared MaaS endpoint, use the full ID from `GET <RHOAI_MODEL_URL>/models`, for example `publishers/<project>/models/<deployment name>`. With [direct inference](#20-optional-direct-model-inference), `RHOAI_MODEL_URL` must end in `/v1`, and the model ID is the deployment name that the same request lists. |
| HTTP 400 with `This model's maximum context length is <n> tokens` | `RHOAI_MODEL_CONTEXT`, or 32768 if it is not set, is larger than the deployment's `--max-model-len`. Set `RHOAI_MODEL_CONTEXT` to the `--max-model-len` value, then stop and start the workbench ([Context length](#context-length)). |
| opencode keeps retrying with `HTTP 429` | The subscription's token limit has been reached. Raise the per-minute limit ([Before you start](#11-before-you-start-publish-the-model-through-models-as-a-service)), or wait until the window resets. |
| HTTP 400 with `"auto" tool choice requires --enable-auto-tool-choice and --tool-call-parser to be set` | Add these vLLM runtime arguments to the model deployment ([Before you start](#11-before-you-start-publish-the-model-through-models-as-a-service)). |
| Replies include the model's reasoning text | Add the `--reasoning-parser` runtime argument for your model to the deployment. |
| TLS or certificate errors when calling the endpoint | opencode trusts the CA bundle that OpenShift AI mounts at `/etc/pki/tls/custom-certs/ca-bundle.crt`, through `NODE_EXTRA_CA_CERTS`. If the endpoint uses a private CA, add it to the cluster-wide CA bundle or to the OpenShift AI custom CA bundle, then stop and start the workbench ([Configure a certificate for workbenches](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/installing_and_uninstalling_openshift_ai_self-managed/working-with-certificates_certs#configuring-a-certificate-for-workbenches_certs)). |
| The workbench stays in image pull | Check the registry credentials (step 1.7). |

## How this maps to Red Hat's documented process

Red Hat documents how to build a custom workbench image on top of a default OpenShift AI image and import it into OpenShift AI. This repository follows that process. Only the content added on top is specific to opencode.

The links point to the OpenShift AI 3.5 documentation. Use the version selector on docs.redhat.com to open the edition for your release.

| Step | Source |
|---|---|
| Publish a model through MaaS and give users API keys | [Govern LLM access with Models-as-a-Service](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/govern_llm_access_with_models-as-a-service/deploy-and-manage-models-as-a-service): publishing a deployed model, subscriptions with token limits, authorization policies and API keys. The [3.5 release notes](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/release_notes/new-features-and-enhancements_relnotes) describe the shared OpenAI-compatible endpoint, where the model name in the request selects the model. |
| Call a deployed model directly, without MaaS | [Making inference requests to deployed models](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/deploying_models/making_inference_requests_to_deployed_models) in *Deploying models*: the token in **Token authentication**, the URL in **Inference endpoints**, and the OpenAI-compatible `/v1` paths of the vLLM runtime. [Direct Model Inference](#20-optional-direct-model-inference) follows it. |
| Build on a default OpenShift AI workbench image | [Create a custom image from a default OpenShift AI image](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/managing_openshift_ai/creating-custom-workbench-images#creating-a-custom-image-from-default-image_custom-images), in the chapter "Create custom workbench images" of *Managing OpenShift AI*. Copy the image location from the ImageStream in `redhat-ods-applications`, write a Containerfile `FROM` that location, then build and push with podman or an OpenShift BuildConfig. |
| Follow Red Hat's guidelines for custom images | [Guidelines to create a custom image from your own image](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/managing_openshift_ai/creating-custom-workbench-images#creating-a-custom-image-from-your-own-image_custom-images), in the same chapter: put nothing in `$HOME`, use multi-stage builds, and move to a newer base image instead of running `dnf update`. This image follows all three. |
| Import the image into OpenShift AI | [Import a custom workbench image](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/managing_openshift_ai/creating-custom-workbench-images#importing-a-custom-workbench-image_custom-images), in the same chapter (dashboard). Or [Create a custom image by using the ImageStream CRD](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/creating_a_workbench/api-custom-image-creating_api-workbench) in *Creating a workbench* (YAML). |
| Meet the workbench routing requirements | [Migrate custom workbench images to the Kubernetes Gateway API](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/managing_resources/introducing-kubernetes-gateway-api_resource-mgmt) in *Managing resources*: serve everything under `${NB_PREFIX}` and answer the health check at `${NB_PREFIX}/api`. The Red Hat base image already does both. This image does not change routing, and step 1.9 checks it. |
| Trust a private certificate authority | [Configure a certificate for workbenches](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/installing_and_uninstalling_openshift_ai_self-managed/working-with-certificates_certs#configuring-a-certificate-for-workbenches_certs) in *Installing and uninstalling OpenShift AI Self-Managed*. Workbenches get the cluster CA bundle at `/etc/pki/tls/custom-certs/ca-bundle.crt`. For tools that do not read the preset environment variables, the procedure says to pass that path explicitly. `NODE_EXTRA_CA_CERTS` does this for opencode. |
| Install a VS Code extension into the code-server image at build time | Not in the product documentation, which covers installing extensions from a running workbench ([Working in code-server](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/working_in_your_data_science_ide/working_in_code_server)). Red Hat's own build of this base image does it: it vendors pinned `.vsix` files from Open VSX and runs `code-server --install-extension` ([Dockerfile](https://github.com/red-hat-data-services/notebooks/blob/rhoai-3.5/codeserver/ubi9-python-3.12/Dockerfile.konflux.cpu#L239-L244), [Extensions.md](https://github.com/red-hat-data-services/notebooks/blob/rhoai-3.5/codeserver/Extensions.md)). |
| Version and update workbench images | The ImageStream CRD procedure: one tag per image version, with `opendatahub.io/workbench-image-recommended: 'true'` on the default version. Users choose a version from the **Version selection** list, and change the image of an existing workbench with **Edit workbench** ([Use project workbenches](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/working_on_projects/using-project-workbenches_projects)). Red Hat versions its own code-server image the same way (`oc get imagestream code-server-notebook -n redhat-ods-applications -o yaml`). |
| opencode configuration and policies | opencode docs: [Enterprise](https://opencode.ai/docs/enterprise/), [Policies](https://opencode.ai/docs/policies/), [Config](https://opencode.ai/docs/config/), [Network](https://opencode.ai/docs/network/) |
| code-server extensions and marketplace | code-server FAQ: [How do I install an extension?](https://coder.com/docs/code-server/FAQ#how-do-i-install-an-extension), [How do I use my own extensions marketplace?](https://coder.com/docs/code-server/FAQ#how-do-i-use-my-own-extensions-marketplace) |

**Support.** Red Hat's procedure [Import a custom workbench image](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/managing_openshift_ai/creating-custom-workbench-images#importing-a-custom-workbench-image_custom-images) states:

> Red Hat supports importing custom workbench images into OpenShift AI but does not support the contents of custom images. You are responsible for ensuring that your custom images produce usable workbenches.

This image contains the Red Hat image unchanged. If a problem also occurs in the default Code Server workbench of the same release, the cause is in Red Hat's image, not in the content that this repository adds. Reproduce it on the default workbench before you open a support case.

## References

Red Hat OpenShift AI Self-Managed 3.5 documentation (use the version selector for your release):

- *Govern LLM access with Models-as-a-Service*: [Deploy and manage Models-as-a-Service](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/govern_llm_access_with_models-as-a-service/deploy-and-manage-models-as-a-service): publishing models, subscriptions, authorization policies and API keys
- *Deploying models*: [Making inference requests to deployed models](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/deploying_models/making_inference_requests_to_deployed_models): the token and inference endpoints of a deployed model
- *Release notes*: [New features and enhancements](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/release_notes/new-features-and-enhancements_relnotes), including the shared `/v1/chat/completions` endpoint of MaaS
- *Managing OpenShift AI*: [Create custom workbench images](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/managing_openshift_ai/creating-custom-workbench-images): building from a default image, the guidelines for custom images, and the import procedure, which includes the support statement
- *Creating a workbench*: [Create a custom image by using the ImageStream CRD](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/creating_a_workbench/api-custom-image-creating_api-workbench)
- *Managing resources*: [Migrate custom workbench images to the Kubernetes Gateway API](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/managing_resources/introducing-kubernetes-gateway-api_resource-mgmt)
- *Working on projects*: [Use project workbenches](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/working_on_projects/using-project-workbenches_projects), including "Update a project workbench"
- *Working in your data science IDE*: [Working in code-server](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/working_in_your_data_science_ide/working_in_code_server)
- *Installing and uninstalling OpenShift AI Self-Managed*: [Configure a certificate for workbenches](https://docs.redhat.com/en/documentation/red_hat_openshift_ai_self-managed/3.5/html/installing_and_uninstalling_openshift_ai_self-managed/working-with-certificates_certs#configuring-a-certificate-for-workbenches_certs)
- Knowledgebase: [Red Hat OpenShift AI: Supported Configurations](https://access.redhat.com/articles/rhoai-supported-configs), including the workbench image support period

Other Red Hat resources:

- Red Hat Ecosystem Catalog: [RHOAI Workbench CodeServer Data Science CPU PY312](https://catalog.redhat.com/en/software/containers/rhoai/odh-workbench-codeserver-datascience-cpu-py312-rhel9/688d13b8101e534d17cda263)
- OpenShift Container Platform 4.21: [Update the global cluster pull secret](https://docs.redhat.com/en/documentation/openshift_container_platform/4.21/html/images/managing-images#images-update-global-pull-secret_using-image-pull-secrets)
- OpenShift AI notebook webhook, which resolves workbench images: [notebook_mutating_webhook.go](https://github.com/red-hat-data-services/kubeflow/blob/rhoai-3.5/components/odh-notebook-controller/controllers/notebook_mutating_webhook.go) (RHOAI 3.5 branch)
- OpenShift AI dashboard, which builds the version list: [spawnerUtils.ts](https://github.com/red-hat-data-services/odh-dashboard/blob/rhoai-3.5/frontend/src/pages/projects/screens/spawner/spawnerUtils.ts) (RHOAI 3.5 branch)

Red Hat source for the base image (RHOAI 3.5 branch):

- [codeserver/](https://github.com/red-hat-data-services/notebooks/tree/rhoai-3.5/codeserver), including [Extensions.md](https://github.com/red-hat-data-services/notebooks/blob/rhoai-3.5/codeserver/Extensions.md), the [Dockerfile](https://github.com/red-hat-data-services/notebooks/blob/rhoai-3.5/codeserver/ubi9-python-3.12/Dockerfile.konflux.cpu) and [run-code-server.sh](https://github.com/red-hat-data-services/notebooks/blob/rhoai-3.5/codeserver/ubi9-python-3.12/run-code-server.sh)

Upstream:

- opencode: [Enterprise](https://opencode.ai/docs/enterprise/), [Policies](https://opencode.ai/docs/policies/), [Config](https://opencode.ai/docs/config/), [Providers](https://opencode.ai/docs/providers/), [Network](https://opencode.ai/docs/network/)
- code-server: [FAQ](https://coder.com/docs/code-server/FAQ)
