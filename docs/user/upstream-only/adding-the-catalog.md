# Build and add a Workload Availability Operator catalog

> **Upstream only.** This is a temporary page, needed until a published Workload
> Availability Operator (WAO) catalog image exists. Skip it if
> `oc get packagemanifest workload-availability-operator -n openshift-marketplace`
> already finds WAO. The documentation team does not convert this page.

Build the WAO operator, bundle and catalog images from this repository, push them
to a registry, and add the catalog to your cluster, so that you can install WAO.

<!-- module: concept -->
## Choose where to push the images

The build produces three images: the operator, the bundle and the catalog. The
cluster pulls them again later, for example when a pod restarts or the catalog
refreshes. All three must stay available for as long as WAO is installed.

- **Recommended: a personal quay.io repository.** The images stay until you
  delete them.
  - quay.io creates a new repository as private when you first push to it. After
    the first push, make the three repositories (`workload-availability-operator`,
    `workload-availability-operator-bundle` and
    `workload-availability-operator-catalog`) public. Alternatively, add a pull
    secret for them to the cluster.
  - Log in before you build: `podman login quay.io`.

- **Testing only: ttl.sh.** No account is needed. The script pushes to ttl.sh by
  default.

  > **WARNING:** ttl.sh deletes images when their lifetime ends: **1 hour by
  > default, 24 hours at most**. After that, any pod restart or catalog refresh
  > fails with `ImagePullBackOff`, and WAO's admission webhooks stop working, so
  > changes to Node Health Check, Self Node Remediation, Fence Agents Remediation
  > and Node Maintenance resources are rejected. You cannot repair WAO in place.
  > You must build and deploy again. Use ttl.sh only for short tests on a
  > disposable cluster, and uninstall WAO before the images expire.

  ttl.sh reads the lifetime from the image tag, for example `:2h` or `:24h`. A
  tag that is not a duration, such as the script's default `v$VERSION`, gets the
  default of **1 hour**. To get 24 hours, set `IMG`, `BUNDLE_IMG` and
  `CATALOG_IMG` to `:24h` tags, as shown in the procedure.

<!-- module: procedure -->
## Build, add the catalog and install WAO with the script

The `hack/wao-make_and_deploy.sh` script builds and pushes the three images,
adds the catalog to the cluster and installs WAO.

### Before you begin

- A clone of this repository. Run the script from any directory; it changes to
  the repository root.
- Go, `make`, `podman` and `uuidgen`. The Makefile uses `podman` by default.
- `oc`, and a kubeconfig for a cluster that you are allowed to change. Log in as
  a user with `cluster-admin` privileges.
- No separate medik8s operators installed on the cluster. See
  [Before you install](../installing.md#before-you-install-the-workload-availability-operator).
- The architecture of the cluster nodes. The build targets `linux/amd64` by
  default (`PLATFORM` in the Makefile). Building on an arm64 workstation with a
  podman machine works, but on some setups building the amd64 catalog image can
  fail under emulation. The medik8s-cli `scripts/poc/install-wao.sh` script shows
  a workaround.
- About 10 minutes. The operator image build also runs the unit and integration
  tests.
- If the `openshift-workload-availability` namespace already exists, it has at
  most one OperatorGroup, and that OperatorGroup selects all namespaces (no
  `spec.targetNamespaces` or `spec.selector`). The script reuses it. It stops
  before building if the namespace has two OperatorGroups, or if the existing
  one targets specific namespaces. See
  [The Subscription never installs the operator](../troubleshooting.md#the-subscription-never-installs-the-operator).

### Procedure

- To push to a personal quay.io repository, run:

  ```terminal
  $ REG=quay.io/<user> KUBECONFIG=<path_to_kubeconfig> hack/wao-make_and_deploy.sh
  ```

- To push to ttl.sh for a short test with the maximum lifetime of 24 hours, set
  the three image references to `:24h` tags:

  ```terminal
  $ REG=ttl.sh/$(uuidgen | tr '[:upper:]' '[:lower:]')
  $ IMG=$REG/workload-availability-operator:24h \
    BUNDLE_IMG=$REG/workload-availability-operator-bundle:24h \
    CATALOG_IMG=$REG/workload-availability-operator-catalog:24h \
    REG=$REG KUBECONFIG=<path_to_kubeconfig> hack/wao-make_and_deploy.sh
  ```

  If you omit these variables, the script pushes to `ttl.sh/<random_uuid>` with
  `v$VERSION` tags, and **the images are deleted after 1 hour**.

Optional variables:

- `VERSION`: The default is `5.1.0-<UTC timestamp>`, so each run uses new tags.
- `IMG`, `BUNDLE_IMG`, `CATALOG_IMG`: Override the full image references. The
  defaults are `$REG/workload-availability-operator:v$VERSION`,
  `$REG/workload-availability-operator-bundle:v$VERSION` and
  `$REG/workload-availability-operator-catalog:v$VERSION`.

The script performs these steps in order. If a step fails, you can fix the
problem and run the remaining steps by hand.

1. Checks the cluster connection with `oc whoami`, and checks the OperatorGroups
   in `openshift-workload-availability`. It stops with an error if the namespace
   has more than one OperatorGroup, or one that targets specific namespaces. If
   it has exactly one, the script prints `Reusing existing OperatorGroup ...`.
2. Builds and pushes the operator image: `make docker-build`, `make docker-push`.
3. Builds and pushes the bundle image: `make bundle-build`, `make bundle-push`.
   It prints the operator image reference from the bundle CSV.
4. Builds and pushes the catalog image: `make catalog-build`, `make catalog-push`.
   It prints the bundle reference from `catalog/index.yaml`.
5. Writes `dist/catalogsource.yaml` (`make catalog-source`) and applies it. This
   creates the `CatalogSource` `wao-poc-catalog` in `openshift-marketplace`.
6. Deletes the catalog pod so that a reused tag is pulled again.
7. Waits for the catalog to become `READY` and for the
   `workload-availability-operator` package to appear.
8. Installs WAO: applies `config/catalog/subscription.yaml` (namespace
   `openshift-workload-availability`, an `OperatorGroup` named
   `workload-availability-operator-group`, and a `Subscription` with
   `installPlanApproval: Automatic`). If the namespace already had an
   OperatorGroup, the script leaves the OperatorGroup out. The script waits up to 10 minutes
   for the subscription to reach `AtLatestKnown`, then for the CSV to reach
   `Succeeded`.
9. Prints the CSV, Deployments and pods, and `workloadavailabilityconfig cluster`.

### Result

The last output shows the CSV with phase `Succeeded` and the `cluster` resource.
WAO is installed. Skip the install procedures in
[Installing the Workload Availability Operator](../installing.md) and continue at
[Enable components](../installing.md#enable-components).

Notes for contributors:

- The build rewrites `bundle/` and `config/manager/kustomization.yaml`. Run
  `make bundle-reset` before you commit changes.
- The component images come from `operands.yaml`, for example
  `quay.io/medik8s/node-healthcheck-operator:wao`. These tags move, so two builds
  can deploy different component code.

<!-- module: procedure -->
## Add the catalog without installing WAO

Use this variant to try the web console or CLI install procedures in
[Installing the Workload Availability Operator](../installing.md).

### Procedure

1. Export the same variables that the script sets:

   ```terminal
   $ export REG=quay.io/<user>
   $ export VERSION=5.1.0-$(date -u +%Y%m%d%H%M%S)
   $ export IMG=$REG/workload-availability-operator:v$VERSION
   $ export BUNDLE_IMG=$REG/workload-availability-operator-bundle:v$VERSION
   $ export CATALOG_IMG=$REG/workload-availability-operator-catalog:v$VERSION
   ```

   For ttl.sh, use a `ttl.sh/<uuid>` `REG` and `:24h` tags instead of
   `v$VERSION`.

2. Build and push the images:

   ```terminal
   $ make docker-build docker-push
   $ make bundle-build bundle-push
   $ make catalog-build catalog-push
   ```

3. Add the catalog to the cluster:

   ```terminal
   $ make catalog-source
   $ oc apply -f dist/catalogsource.yaml
   ```

4. Wait for the catalog to serve:

   ```terminal
   $ oc -n openshift-marketplace wait catalogsource/wao-poc-catalog \
       --for=jsonpath='{.status.connectionState.lastObservedState}'=READY --timeout=5m
   ```

   The package manifest appears about 20 seconds after the catalog reports
   `READY`. Until then, the command in the result returns `NotFound`; run it
   again.

### Result

- WAO is available in the catalog:

  ```terminal
  $ oc get packagemanifest workload-availability-operator -n openshift-marketplace
  ```

- Continue with [Installing the Workload Availability Operator](../installing.md).
  Use `wao-poc-catalog` as the `source` of the `Subscription`. In the web console,
  WAO appears in **Ecosystem → Software Catalog**.

If you push again with the same tags, delete the catalog pod so that OLM pulls
the new image:

```terminal
$ oc -n openshift-marketplace delete pod -l olm.catalogSource=wao-poc-catalog
```

<!-- module: procedure -->
## Remove the catalog

After you uninstall WAO, remove the catalog:

```terminal
$ oc delete catalogsource wao-poc-catalog -n openshift-marketplace
```

Optionally, delete the three repositories from quay.io.
