# Golden workbench image: Red Hat OpenShift AI code-server + opencode
#   - opencode CLI            -> /usr/local/bin/opencode
#   - sst-dev.opencode (VSIX) -> code-server built-in extensions (every user, every workbench, cannot be uninstalled)
#   - admin-managed config    -> /etc/opencode/opencode.json (highest precedence, policies cannot be overridden)
#                                and opencode.jsonc (context length from RHOAI_MODEL_CONTEXT)
#
# BASE_IMAGE is the exact Red Hat image behind the RHOAI "Code Server | Data Science | CPU | Python 3.12"
# workbench (ImageStream code-server-notebook, tag 3.5, RHOAI 3.5.4). Re-pin it after every RHOAI upgrade:
# a z-stream upgrade moves the existing tag to a new digest, a minor upgrade adds a new tag.
#   oc get is code-server-notebook -n redhat-ods-applications \
#     -o jsonpath='{range .spec.tags[*]}{.name}{"  "}{.from.name}{"\n"}{end}'
ARG BASE_IMAGE=registry.redhat.io/rhoai/odh-workbench-codeserver-datascience-cpu-py312-rhel9@sha256:40bae06a0d70624f9235bd73b4ce9770397f450ddb7ddeefd649d5e13b21a1ce

# -----------------------------------------------------------------------------------------------
# Stage 1 - unpack and check the vendored artifacts. Uses the same Red Hat base, so no additional
# image source is introduced. Only the unpacked outputs are copied into the final image, which keeps
# the 130 MB tarball and the build scratch files out of the final layers.
# -----------------------------------------------------------------------------------------------
FROM ${BASE_IMAGE} AS staging
ARG OPENCODE_EXT_VERSION=1.0.0
USER 0
WORKDIR /staging
COPY artifacts/ ./
COPY config/opencode.json config/opencode.jsonc ./etc/opencode/
RUN set -euo pipefail \
 && tar -xzf opencode-cli/opencode-linux-x64.tar.gz --no-same-owner opencode \
 && chmod 0755 opencode \
 && HOME=/staging/home ./opencode --version \
 && mkdir -p cs/ext cs/data \
 && HOME=/staging/cs code-server \
      --extensions-dir /staging/cs/ext \
      --user-data-dir /staging/cs/data \
      --install-extension "opencode-vscode/sst-dev.opencode-${OPENCODE_EXT_VERSION}.vsix" \
 && test -f "cs/ext/sst-dev.opencode-${OPENCODE_EXT_VERSION}/package.json" \
 && chmod -R u=rwX,go=rX cs/ext etc \
 && test -d /usr/lib/code-server/lib/vscode/extensions

# -----------------------------------------------------------------------------------------------
# Stage 2 - the golden image: Red Hat base + three COPY layers + environment. No RUN, so nothing
# else in the Red Hat base changes.
# -----------------------------------------------------------------------------------------------
FROM ${BASE_IMAGE}
ARG BASE_IMAGE
ARG OPENCODE_VERSION=2.4.1
ARG OPENCODE_EXT_VERSION=1.0.0
ARG IMAGE_VENDOR="Internal build"
# Git commit of this build repository, for traceability (shown in the image labels).
ARG BUILD_COMMIT=""
# Optional model endpoint built into the image (README "Configure the model endpoint", option B). Empty by
# default: each workbench sets RHOAI_MODEL_URL and RHOAI_MODEL_ID as environment variables (option A), which
# also override any value built in here. To build them in, fill in argfile.conf and build with
# --build-arg-file argfile.conf. With Models-as-a-Service: RHOAI_MODEL_URL=https://<maas-gateway-host>/v1
# and RHOAI_MODEL_ID=publishers/<project>/models/<deployment name>. Never pass a key or token here.
ARG RHOAI_MODEL_URL=""
ARG RHOAI_MODEL_ID=""
# Optional model context length in tokens, the model's --max-model-len (README "Context length"). Empty by
# default: opencode then uses 32768 from config/opencode.json. A workbench variable overrides it.
ARG RHOAI_MODEL_CONTEXT=""
# Extension marketplace that users see in code-server.
#   {}      (default) no marketplace: users cannot install or update extensions from the internet, so
#           the versions baked into this image are the only ones available.
#   ""      code-server default, the public https://open-vsx.org
#   JSON    an internal Open VSX mirror, for example
#           {"serviceUrl":"https://openvsx.example.com/vscode/gallery","itemUrl":"https://openvsx.example.com/vscode/item"}
ARG EXTENSIONS_GALLERY={}

LABEL name="codeserver-opencode-workbench" \
      vendor="${IMAGE_VENDOR}" \
      summary="OpenShift AI code-server workbench with opencode" \
      description="Red Hat OpenShift AI code-server workbench with the opencode CLI ${OPENCODE_VERSION}, the sst-dev.opencode ${OPENCODE_EXT_VERSION} VS Code extension and an admin-managed opencode configuration." \
      io.k8s.display-name="Code Server + opencode | CPU | Python 3.12" \
      io.k8s.description="Red Hat OpenShift AI code-server workbench with opencode preinstalled." \
      org.opencontainers.image.base.name="${BASE_IMAGE}" \
      org.opencontainers.image.revision="${BUILD_COMMIT}" \
      opencode.version="${OPENCODE_VERSION}" \
      opencode.extension.version="${OPENCODE_EXT_VERSION}"

# Root-owned and not group-writable: the workbench runs with a random UID in group 0, so it can read
# and execute these files but cannot modify them.
COPY --from=staging --chown=0:0 /staging/opencode /usr/local/bin/opencode
COPY --from=staging --chown=0:0 /staging/cs/ext/sst-dev.opencode-${OPENCODE_EXT_VERSION} /usr/lib/code-server/lib/vscode/extensions/sst-dev.opencode-${OPENCODE_EXT_VERSION}
COPY --from=staging --chown=0:0 /staging/etc/opencode /etc/opencode

# NODE_EXTRA_CA_CERTS: opencode is a Bun binary and ignores SSL_CERT_FILE; RHOAI mounts the cluster
# trusted CA bundle at this path in every workbench.
# OPENCODE_DISABLE_*: no self-update, no model catalogue download from models.dev, no free hosted models.
ENV NODE_EXTRA_CA_CERTS=/etc/pki/tls/custom-certs/ca-bundle.crt \
    OPENCODE_DISABLE_AUTOUPDATE=true \
    OPENCODE_DISABLE_MODELS_FETCH=true \
    OPENCODE_DISABLE_FREE_MODELS=true \
    EXTENSIONS_GALLERY=${EXTENSIONS_GALLERY} \
    RHOAI_MODEL_URL=${RHOAI_MODEL_URL} \
    RHOAI_MODEL_ID=${RHOAI_MODEL_ID} \
    RHOAI_MODEL_CONTEXT=${RHOAI_MODEL_CONTEXT}

USER 1001
