# WAO — Workload Availability Operator

The Workload Availability Operator (WAO) is a single operator that consolidates the [medik8s](https://github.com/medik8s) operators and deploys them as managed operands. 
  * _Note that each operand continues to be developed in their respective repositories with WAO serving primarily as a means of packaging these operands and deploying as a single unit._

WAO installs all six upstream components as managed operands:

| Component | What it does |
| --- | --- |
| [Node Health Check (NHC)](https://github.com/medik8s/node-healthcheck-operator) | Watches node health and creates remediation requests from templates |
| [Self Node Remediation (SNR)](https://github.com/medik8s/self-node-remediation) | Remediates unhealthy nodes with per-node agents that reboot themselves |
| [Storage Based Remediation (SBR)](https://github.com/medik8s/storage-based-remediation) | Remediates nodes through shared-storage messaging and per-node agents |
| [Fence Agents Remediation (FAR)](https://github.com/medik8s/fence-agents-remediation) | Remediates nodes by running fence agents against their management interfaces |
| [Machine Deletion Remediation (MDR)](https://github.com/medik8s/machine-deletion-remediation) | Remediates nodes by deleting their Machine so the Machine API replaces it |
| [Node Maintenance (NMO)](https://github.com/medik8s/node-maintenance-operator) | Cordons and drains a node on explicit request |

**This operator does NOT intend to change the behavior or functionality of the underlying components.  Success for this operator is to simplify the publishing of the operands as a single entity.**

## The main idea

Today each component is a separate OLM package with its own CSV, its own API
ownership and its own upgrade lifecycle. WAO replaces that with **one OLM package
that owns all the component APIs** plus a cluster-scoped `WorkloadAvailabilityConfig`
named `cluster`. A lifecycle controller installs each component's unchanged
controller-manager as a separate operand when an administrator enables it. Every
component starts with **`enabled: false`**.

```sh
❯ oc get workloadavailabilityconfig -o yaml
apiVersion: v1
items:
- apiVersion: workloadavailability.medik8s.io/v1alpha1
  kind: WorkloadAvailabilityConfig
  metadata:
    name: cluster
  ...
  spec:
    components:
      fenceAgentsRemediation:
        enabled: false
      machineDeletionRemediation:
        enabled: false
      nodeHealthCheck:
        enabled: false
      nodeMaintenance:
        enabled: false
      selfNodeRemediation:
        enabled: false
      storageBasedRemediation:
        enabled: false
    ...
```
  - Set `spec.components.<key>.enabled` to `true` to enable a component. The default is `false` for all six components.
  - Set `spec.components.<key>.manager.resources` to configure its manager CPU and memory. Omitted resource values retain the packaged defaults.

See [Configure operand manager resources](docs/configuring-operand-resources.md) for examples, console instructions, validation, and migration requirements.


## Getting Started
### Persona: Cluster Administrator 
 - See: Cluster administrator documentation at: [docs/user/README.md](docs/user/README.md)

## Developer Documentation (Medik8s Contributor)
1. Start with reviewing the initial design:
    - Read: [github.com/medik8s/.github/blob/main/designs/workload-availability-operator/0075-consolidated-operator/README.md](https://github.com/medik8s/.github/blob/main/designs/workload-availability-operator/0075-consolidated-operator/README.md)
2. Read the Overview for a developer
    - Read: [docs/Overview](docs/Overview.md)

### Repository Layout

| Path | Contents |
| --- | --- |
| `operands.yaml` | Developer-selected source checkout paths, expected branches, and image repositories/tags |
| `api/v1alpha1/` | The `WorkloadAvailabilityConfig` API |
| `internal/controller/` | The lifecycle controller and default-config bootstrap |
| `internal/operands/` | Embedded runtime manifests and renderer |
| `config/operands/<key>/config/` | Complete copied upstream `config/` tree; replaced when refreshing that operand |
| `config/operands/<key>/overlays/{rbac,runtime}/` | WAO-owned packaging and runtime adjustments; retained when refreshing |
| `hack/update-operand-manifests.sh` | Local config copying and selected image synchronization |
| `hack/operand-image-refs.sh`, `hack/sync-operand-images.sh` | Offline validation of `operands.yaml` and `RELATED_IMAGE_*` synchronization into the manager Deployment |
| `hack/verify-operand-manifests.sh` | Generated consistency and RBAC/bundle shape checks |
| `bundle/` | Generated OLM bundle: one CSV, thirteen CRDs, operand RBAC |
| `config/catalog/`, `catalog/` | Catalog templates and rendered file-based catalog |

### Updating operand configuration

WAO copies each operand's `config/` tree and applies its own Kustomize overlays.
Refreshing the copy leaves WAO's adjustments intact. WAO is following a pattern seen in how [OADP updates operand configuration](https://github.com/openshift/oadp-operator/blob/oadp-dev/Makefile).

- See WAO's [docs/operand-config-overlays.md](docs/operand-config-overlays.md) for background information of what/why we are doing this.
- See WAO's [docs/updating-operand-manifests.md](docs/updating-operand-manifests.md) for guidance of how to update an operand.

### Install from source
As a developer you can build/deploy from source via targets in the Makefile, below are 2 examples you may follow

#### `make dev-olm-deploy`

Use the shared [medik8s/tools](https://github.com/medik8s/tools) targets to build and install WAO:

```sh
KUBECONFIG=/path/to/disposable.kubeconfig make dev-olm-deploy DEV_CLUSTER_TYPE=external
KUBECONFIG=/path/to/disposable.kubeconfig make dev-olm-undeploy DEV_CLUSTER_TYPE=external
```

The build includes your uncommitted WAO changes. External-cluster images use ttl.sh
with a short TTL (default two hours); redeploy if they expire. Development packaging
rewrites the bundle and manager image setting; run `make bundle-reset` before tests
or a commit. Every component keeps `enabled: false` after installation.

#### hack/wao-make_and_deploy.sh
Use (or read as a reference) [hack/wao-make_and_deploy.sh](hack/wao-make_and_deploy.sh) to run through the make commands to build WAO from source and deploy to a cluster.

When you want to uninstall WAO you may refer to [hack/wao-purge.sh](hack/wao-purge.sh) to perform a thorough uninstall WAO.
 
### Uninstall

For the full administrator procedure, see
[Uninstalling the Workload Availability Operator](docs/user/uninstalling.md).

Before you start, confirm that no component has active work. Disabling a
component stops its manager: an active `NodeMaintenance` keeps its node cordoned,
and remediation requests keep their finalizers.

```sh
oc get selfnoderemediation,fenceagentsremediation,machinedeletionremediation,storagebasedremediation -A
oc get nodemaintenance
```

1. Set every component's `enabled` field to `false`.
   Wait for each phase to be `Disabled` or `DisableIncomplete`.
2. Delete the config: `oc delete workloadavailabilityconfig cluster`. Its finalizer
   removes any remaining operand objects. WAO creates a new all-Disabled config the
   next time it starts (D4), which is harmless.
3. Delete the Subscription and the CSV in `openshift-workload-availability`.
4. If the installer retained `workload-availability-operator-remediation-providers`, delete its ClusterRoleBinding first and then its ClusterRole. A retained binding could grant permissions to a future account with the same name.

### Running tests
If you want to run tests, run:
```sh
make test                     # Go unit and envtest suites
make test-offline             # verify-operand-manifests plus the operand pipeline regression tests (no cluster)
make e2e-tests                # rhwa-system-tests against a deployed WAO (KUBECONFIG required)
make e2e-ci-test              # same, but runs the tests in the prebuilt CI image via CONTAINER_TOOL
```

GitHub Actions runs the Go suites, lint, `make verify-operand-manifests` and the offline tests.

#### e2e tests
The bulk of tests are here: [openshift/rhwa-system-tests](https://github.com/openshift/rhwa-system-tests/tree/main)

The e2e targets run the same rhwa-system-tests feature and label filter as the
CI prow job, either from a tmp-dir clone (`e2e-tests`) or from the prebuilt CI
image (`e2e-ci-test`). See [Run e2e tests](docs/e2e-tests.md) for
prerequisites, variables, and examples.


## Security notes

- Operand RBAC is not created by WAO. It ships in the WAO CSV (operand ServiceAccount
  permissions, via `--extra-service-accounts`) and as twenty-one standalone ClusterRoles in the
  bundle, and OLM creates it at install. Six operand ServiceAccounts are folded into the CSV; the
  SBR agent's RBAC (ServiceAccount `sbr-operator-sbr-agent`, ClusterRoles
  `sbr-operator-sbr-agent-role` and `sbr-operator-sbr-agent-privileged-scc`, and a
  ClusterRoleBinding) ships as standalone bundle objects instead, because the SBR manager creates
  ClusterRoleBindings to those two ClusterRoles by name at runtime and a folded role would get an
  OLM-generated name. The operand ServiceAccounts and roles therefore exist
  from install onward, even while every component is Disabled. WAO's manager also receives
  the rules of every provider ClusterRole labeled `rbac.ext-remediation/aggregate-to-ext-remediation: "true"`.
  A provider role can grant writes to remediation requests. See [NHC admission permissions](docs/nhc-webhooks.md).
  The operand rules include:
  - SCC `use` on `privileged`, because the SNR and SBR CSVs grant it for their agents;
  - NMO's `oauth.openshift.io` wildcard;
  - cluster-wide `clusterroles` and `clusterrolebindings` management from NHC and SBR.
- For the `AllNamespaces` OperatorGroup, OLM promotes each CSV's namespaced `permissions`
  to cluster-wide roles and appends get/list/watch on `namespaces`. For FAR this means its
  manager can read Secrets (fence credentials) in every namespace, which upstream FAR requires.
- Enabling SNR starts privileged node agents on every eligible node.

## License

Apache License 2.0; see [LICENSE](LICENSE).
