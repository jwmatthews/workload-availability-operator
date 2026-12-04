# Updating operand manifests

WAO copies an operand's local `config/` tree and applies its own Kustomize
overlays; [operand-config-overlays.md](operand-config-overlays.md) explains why. Choose the source and image tags in [operands.yaml](../operands.yaml),
refresh the copy, then generate runtime objects and package the bundle when ready.

Run these commands from the WAO repository root. You need Git, Bash, Make, Go,
and jq. Make installs yq, Kustomize, and packaging tools through their existing
dependency targets when needed.

## Quick start

```sh
# First edit operands.yaml: checkout paths, expected branches, image repositories/tags.

####
## Step 1: Copy the operand config and synchronize its image settings.
####
# To refresh all six operands, use `make update-operand-manifests` in place of the
# single-operand update. Configure all six checkout paths and branches first.
make update-operand-manifests

# --or-- if you want to just copy one operand's config and synchronize its image settings.
# make update-nhc-manifests

###
# Step 2: Render the operand manifests. 
###
# Generate runtime YAML from WAO's copied config.
make operand-manifests

# Review the changes.
git status --short
git diff

###
# Step 3: Package the bundle.
###
# Generate normalized bundle content when ready to package.
make bundle-reset

# Check consistency and run the offline regression tests.
make check
make test-offline
```

The three steps have separate responsibilities:

- **Copy:** `update-nhc-manifests`, `update-snr-manifests`, `update-sbr-manifests`,
  `update-far-manifests`, `update-mdr-manifests`, and `update-nmo-manifests` refresh one
  operand and synchronize its image settings. `update-operand-manifests` does all six
  sequentially. These targets neither render objects nor generate a bundle.
- **Render:** `operand-manifests` synchronizes `RELATED_IMAGE_*` in
  `config/manager/manager.yaml` and generates `internal/operands/manifests/<key>/objects.yaml`.
  The embedded objects carry `__WAO_<ENV>__:placeholder` image tokens that the operator
  replaces with its `RELATED_IMAGE_*` values at reconcile time. It needs no operand checkout.
- **Package:** `bundle` or `bundle-reset` generates the OLM bundle from copied CRDs
  and WAO RBAC overlays. Platform-specific adjustments belong in overlays/packaging,
  selected through `MANIFESTS_DIR`. This change retains the existing OpenShift
  integration; `bundle-k8s` is currently an alias, not a separate Kubernetes bundle.


## Configure the source and images

Edit the existing entries in `operands.yaml`. For example, the NHC entry contains:

```yaml
operands:
  nhc:
    source:
      path: ../node-healthcheck-operator
      branch: main
    images:
      RELATED_IMAGE_NHC_MANAGER:
        repository: quay.io/medik8s/node-healthcheck-operator
        tag: latest
      RELATED_IMAGE_NHC_CONSOLE:
        repository: quay.io/medik8s/node-remediation-console
        tag: latest
```

Keep the other operand entries in the file. Set these values for your checkout:

- `source.path`: the operand's Git repository root. Relative paths resolve from
  WAO's root; absolute paths also work. Use explicit paths; `~` and `$VARIABLE`
  are not expanded inside YAML.
- `source.branch`: the branch already checked out in that repository. The helper
  checks the name and leaves the checkout unchanged. Uncommitted and untracked
  files under `config/` are included in the copy. Git worktrees are supported.
- `images.*.repository` and `tag`: the image to use, expressed separately. Tags
  such as `latest`, `wao`, or `v0.12.0` are used literally. Each image is selected
  independently, including the NHC console and SBR agent.

The runtime overlays under `config/operands/<key>/overlays/runtime/` are static: they
bake `__WAO_<ENV>__:placeholder` tokens into the generated objects, and the operator
replaces them with its `RELATED_IMAGE_*` values at reconcile time. A tag change never
edits them.

The helper trusts your source/image combination. Copying and rendering require
no published image, registry access, digest resolution, or source commit
discovery. The selected images must be available when you later run the operands.

If only image selections changed, run `make operand-manifests` directly. A source
refresh is needed when you want to copy updated configuration from a checkout.

## Choose the update target

These targets each refresh one operand:

```sh
make update-nhc-manifests
make update-snr-manifests
make update-sbr-manifests
make update-far-manifests
make update-mdr-manifests
make update-nmo-manifests
```

For all operands, use:

```sh
make update-operand-manifests
```

The aggregate validates all selected inputs before replacement and processes the
six operands sequentially, including under parallel Make. Use it for an all-operand
refresh; individual update targets share the manager YAML file and should not be
invoked together with `make -j`.

## What to expect

An update prints a line for each copied operand, for example:

```text
== nhc: copying config/ from the selected working tree
```

The commands have separate outputs:

| Command | Expected changes |
| --- | --- |
| `make update-nhc-manifests` | Replace `config/operands/nhc/config/`; synchronize NHC `RELATED_IMAGE_*` values in `config/manager/manager.yaml` |
| `make update-operand-manifests` | Perform the same update for all six operands |
| `make operand-manifests` | Synchronize all `RELATED_IMAGE_*` values; generate `internal/operands/manifests/<key>/objects.yaml` |
| `make bundle-reset` | Generate and normalize `bundle/` from copied CRDs and WAO packaging configuration |

Refreshing a copy removes stale files deleted upstream. WAO-owned
`config/operands/<key>/overlays/{rbac,runtime}/` directories are retained and never
edited by an update.

Update targets stop after copying and image synchronization. Runtime generation
uses the configuration already copied into WAO and requires no operand checkout.
Neither step generates a bundle, applies resources to a cluster, or enables a
component. Repeating a command with identical inputs may produce no diff.

Supported Make build targets (`manager`, `run`, `docker-build`, and shared
`dev-build`) run `operand-manifests` before compiling. Before a direct
`podman build` or `docker build`, run `make operand-manifests` yourself.

## Review and troubleshoot

Review `operands.yaml`, copied configuration, image settings, generated runtime
objects, and any later bundle diff. Keep machine-specific checkout paths out of
shared changes unless they are intentional. Make integration adjustments in WAO's
overlays; a later refresh replaces files inside the copied `config/` directory.

`make verify-operand-manifests` regenerates in place, compares against the files it
found, restores them, and reports any drift; it also checks RBAC/bundle shape. Bundle freshness is checked separately by
`make test`, which requires a clean checkout; see [AGENTS.md](../AGENTS.md) for the
full commit/test workflow.

| Error | Action |
| --- | --- |
| Missing checkout, wrong Git root, or missing `config/` | Correct `source.path` to a local operand repository root containing `config/` |
| Branch mismatch or detached HEAD | Put the checkout on the intended branch yourself, or correct `source.branch` |
| Invalid image input or missing/duplicate image destination | Check the repository/tag fields; inspect the named `RELATED_IMAGE_*` entry in `config/manager/manager.yaml` |
| Kustomize failure, unreplaced placeholder, or an image field that is not a WAO placeholder | Check whether upstream files, resource names or image names changed and adjust WAO's overlays accordingly |

Input and branch checks fail before copied configuration is replaced. After
correcting an error, rerun the affected update or generation command. Review any
generated changes already present from an earlier attempt.
