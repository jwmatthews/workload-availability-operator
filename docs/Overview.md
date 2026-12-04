# Overview of Workload Availability Operator

The Workload Availability Operator (WAO) packages six medik8s operators as one
installation. It intends to simplify publishing and installation while preserving
the existing behavior.

See [github.com/medik8s/.github/tree/main/designs/workload-availability-operator/0075-consolidated-operator](https://github.com/medik8s/.github/tree/main/designs/workload-availability-operator/0075-consolidated-operator) for more in depth design.

## High Level Understanding
![WAO High Level](images/WAO_High_Level.svg)
 
### WAO is a single operator that manages operands

WAO treats the existing medik8s operators as **operands** which are managed by the WAO operator.

WAO is responsible for:
- **CRDs** - Collecting all of the operand CRDs and packaging so OLM will deploy.
  - This means that all of the operand CRDs are installed into the cluster at time of WAO installation.
  - CRDs are NOT gated on the WAO operator's `enabled` state.
- **RBAC** - Collecting all of the operand RBAC related files and packaging in the WAO bundle so OLM will deploy on install of WAO.
- **Runtime manifests** - Understanding the runtime manifests for each operand and deploying them when the operand is `enabled`.
  - and...cleaning them up when the operand is `disabled`.

WAO is **not** responsible for the business logic of each operand.
- Each operand will continue to be developed in its own repository.
- Operand changes are intended to be minimal to none
  - As of today we have not made any changes to any of the operands, yet its likely will want to refactor the webhooks soon to allow them to be brought into the main WAO manager process.

### Recap of responsibilities: OLM - WAO - Operand
- **OLM**
  - On install of WAO
    - Deploys all CRDs (including all operand CRDs and WAO's CRDs)
    - Deploys all RBAC (including all operand RBAC and WAO's RBAC)
    - Deploys the WAO operator
    - Deploys Webhooks
- **WAO**
  - Serves operand webhooks, these have been copied from each operand and are running in the main WAO manager process.
  - On enable
    - Deploys the operand's runtime manifests
  - On disable
    - Removes the operand's runtime manifests
- **Operand**
  - Responsible for reconciling its CRs

### What does install of WAO look like?

1. Install the WAO operator via OLM
2. The WAO operator creates the `WorkloadAvailabilityConfig` CR called `cluster` on bootstrap
    - Only one instance of a `WorkloadAvailabilityConfig` is allowed as per validation in the `WorkloadAvailabilityConfig` CRD
3. All operands are set to be disabled by default
4. User needs to enable operands 
5. After enabling operands, the WAO operator will reconcile the operand's runtime manifests
6. It will create the Deployment, Service, ConfigMaps, and Webhooks of the operand.
    - Example: [internal/operands/manifests/nhc/objects.yaml](internal/operands/manifests/nhc/objects.yaml)
    - Example: [internal/operands/manifests/snr/objects.yaml](internal/operands/manifests/snr/objects.yaml)
    - Example: [internal/operands/manifests/sbr/objects.yaml](internal/operands/manifests/sbrobjects.yaml)


## Why the design uses these boundaries

- **Keep the upstream operators unchanged.** WAO consumes published component
  images. Each project retains its controllers and APIs, while WAO provides one
  installation and upgrade lifecycle.
- **Let OLM install permissions.** OLM creates component service accounts and
  role-based access control (RBAC) resources during installation. WAO manages
  component workloads. Component permissions remain present when a component
  is disabled.
- **Start with every component disabled.** Installing WAO creates no component
  controller, remediation policy, remediation request, native configuration, or
  node agent. Administrators choose which components to activate.
- **Preserve resource ownership.** WAO reports a conflict if a required object
  already exists without WAO ownership. It does not adopt that object.
- **Make disabling explicit.** WAO removes the resources it manages.

#### How does a user enable/disable an operand?

Edit the `WorkloadAvailabilityConfig` CR called `cluster` to enable or disable an operand.

**Enabling a component can have immediate effects.** For example, SNR starts
privileged node agents when enabled, while SBR will wait for further configuration before launching it's agents.

Disabling a component stops its manager. It also deletes SNR agent DaemonSets
in the install namespace and SBR agent DaemonSets across all namespaces, waiting
for the managers to stop before removing agents. Other objects created by the component (config CRs,
native API objects, certificates) can remain active or await that manager. WAO
reports detected retained objects in `status.components[].retainedResources`
with phase `DisableIncomplete`.
**Note:** It is currently the administrators responsibility to complete active maintenance or remediations before disabling a component.

#### What Enabled and Disabled mean

**Enabled** (`enabled: true`) applies the component's operand objects with server-side apply: the
manager Deployment, Services, ConfigMaps and webhook configurations, rendered from the
copied upstream configuration (the `objects.yaml` embedded in the binary) with the selected
image references substituted. The operand ServiceAccounts, Roles and bindings are not part of
this: OLM creates them from the WAO CSV at install, and they exist whether or not the
component is Enabled. The phase becomes
`Available` once the managers are ready and, for NHC, SNR, FAR and NMO, the
service-ca CA bundles are injected into the webhooks.

**Disabled** (`enabled: false`, the default for every component) means WAO has not created, or has
removed, the operand objects it renders (not the OLM-owned RBAC). Specifically:

- Installing WAO creates no remediation policy, remediation request, native config,
  node agent, operand Deployment or webhook configuration. The CRDs are installed
  regardless, because the CSV owns them (D8).
- Disabling removes the component's webhook configurations along with the manager. A `Fail` webhook without a backend would block even deleting the component's objects, and WAO never switches a webhook to `Ignore`. While a component is disabled its objects are not validated.
  FAR, NHC, NMO and SNR are the exceptions: the WAO manager serves their admission in each state. See [FAR admission webhooks in WAO](docs/far-webhooks.md), [NHC admission webhooks in WAO](docs/nhc-webhooks.md), [NMO admission webhook in WAO](docs/nmo-webhooks.md) and [SNR admission webhooks in WAO](docs/snr-webhooks.md).
  A `SelfNodeRemediationConfig` that is created while SNR is disabled is validated, but no agent starts until SNR is enabled.
  A `NodeMaintenance` that is created while NMO is disabled is validated, but no controller acts on it until NMO is enabled.
  A `NodeHealthCheck` whose status shows a remediation stays protected while NHC is disabled; the NHC document gives the procedure.
- Disable is **manager-level**. It removes the component manager and webhooks,
  and for SNR and SBR also deletes their agent DaemonSets. WAO waits for the
  manager Deployment and its pods to disappear before deleting agent DaemonSets,
  then waits for their pods to terminate. These stages report `Progressing` and
  preserve the pods' termination grace periods. SBR agent cleanup and retained
  config reporting cover every namespace; SNR remains scoped to the install
  namespace. It does **not** stop
  other objects the component created: SNR's default config, template and
  certificate Secret stay, as would SBR's config and storage objects. WAO reports
  this as phase `DisableIncomplete` with the objects listed in `retainedResources`.
- Native objects that a disabled manager would reconcile are stranded: an active
  `NodeMaintenance` keeps its node cordoned, and FAR, MDR, SNR and SBR remediation
  objects keep their finalizers. Disable a component only when it has no active
  work.
- Objects the upstream managers create at runtime (NHC's aggregation ClusterRole,
  ConsolePlugin and the `medik8s-leases` namespace) are left behind by upstream,
  not by WAO. WAO never adopts or deletes objects it did not create.

#### Example of the WorkloadAvailabilityConfig cluster resource

See [/config/samples/workloadavailability_v1alpha1_workloadavailabilityconfig.yaml](/config/samples/workloadavailability_v1alpha1_workloadavailabilityconfig.yaml)
```yaml
apiVersion: workloadavailability.medik8s.io/v1alpha1
kind: WorkloadAvailabilityConfig
metadata:
  name: cluster
spec:
  components:
    nodeHealthCheck:
      enabled: false
    selfNodeRemediation:
      enabled: false
    storageBasedRemediation:
      enabled: false
    nodeMaintenance:
      enabled: false
    fenceAgentsRemediation:
      enabled: false
    machineDeletionRemediation:
      enabled: false
```

- For testing there is a script [hack/enable_all.sh](../hack/enable_all.sh)
- You can also tweak the memory and cpu limits and requests for each operand, [config/samples/workloadavailability_v1alpha1_workloadavailabilityconfig_resources.yaml](../config/samples/workloadavailability_v1alpha1_workloadavailabilityconfig_resources.yaml)
    - See [docs/configuring-operand-resources.md](/docs/configuring-operand-resources.md) for more info
  
### How upstream configuration becomes a WAO release
WAO copies each operand's `config/` tree and applies its own Kustomize overlays.
Refreshing the copy leaves WAO's adjustments intact. WAO is following a pattern seen in how [OADP updates operand configuration](https://github.com/openshift/oadp-operator/blob/oadp-dev/Makefile).

- See WAO's [docs/operand-config-overlays.md](docs/operand-config-overlays.md) for background information of what/why we are doing this.
- See WAO's [docs/updating-operand-manifests.md](docs/updating-operand-manifests.md) for guidance of how to update an operand.

Below is additional context to help share information. 

WAO copies each upstream operand's `config/` directory into this repository under `config/operands/<operand-name>/config`. Kustomize
overlays apply WAO's adjustments without editing the copied files.

#### Concerns for an operand developer
##### How do we sync operand changes to WAO?
When we talk about WAO managing an operand we can think of the below concerns
- Operand Image(s): WAO needs to know what images to use for the operand
- CRDs:  WAO needs to have the CRD definitions which match the operand's image
- RBAC:  WAO needs to have the RBAC resources which match the operand's image
- Webhooks: WAO needs to serve the operands webhooks from the WOA manager so the webhooks are available even when the operand is disabled.
- Runtime manifests: WAO needs to know what runtime manifests to deploy for the operand

The above (minus webhooks) are addressed by:
1. Copying the operand's `config` directory into `config/operands/<operand-name>/config`
    - Each operand has it's own directory at `config/operands/<operand-name>/`
    - Under this directory are 2 subdirectories
      - `config/` - contains the operand's configuration files, a direct copy from the operand repo
      - `overlays/` - contains kustomization.yaml files that assemble a manifest from the above config files
         - `overlays/rbac` - 
         - `overlays/runtime` 
    - The files under `config` are referenced for building:
      - CRDs: [config/operands/crd/kustomization.yaml](/config/operands/crd/kustomization.yaml)
      - RBAC + Runtime manifests
        - Example of NHC, similar pattern for each operand:
            - RBAC: [config/operands/nhc/overlays/rbac/kustomization.yaml](/config/operands/nhc/overlays/rbac/kustomization.yaml)
            - Runtime manifests: [config/operands/nhc/overlays/runtime/kustomization.yaml](/config/operands/nhc/overlays/runtime/kustomization.yaml)
              - which generates the runtime manifests to create when the operand is enabled
                - [internal/operands/manifests/nhc/objects.yaml](/internal/operands/manifests/nhc/objects.yaml)
                - The above objects.yaml is embedded in the WAO manager process and contains the Deployment, Services, ConfigMaps, and Webhooks of the Operand to manage.
      
2. Specify the operand image(s) by editing [`config/manager/manager.yaml`](/config/manager/manager.yaml)
  ```yaml
  env:
    - name: OPERATOR_NAMESPACE
      valueFrom:
        fieldRef:
          fieldPath: metadata.namespace
    - name: RELATED_IMAGE_NHC_MANAGER
      value: quay.io/medik8s/node-healthcheck-operator:wao
    - name: RELATED_IMAGE_NHC_CONSOLE
      value: quay.io/medik8s/node-remediation-console:wao
    - name: RELATED_IMAGE_SNR_MANAGER
      value: quay.io/medik8s/self-node-remediation-operator:wao
    - name: RELATED_IMAGE_SBR_MANAGER
      value: quay.io/medik8s/storage-based-remediation-operator:wao
    - name: RELATED_IMAGE_SBR_AGENT
      value: quay.io/medik8s/storage-based-remediation-agent:wao
    - name: RELATED_IMAGE_FAR_MANAGER
      value: quay.io/medik8s/fence-agents-remediation-operator:wao
    - name: RELATED_IMAGE_MDR_MANAGER
      value: quay.io/medik8s/machine-deletion-remediation-operator:wao
    - name: RELATED_IMAGE_NMO_MANAGER
      value: quay.io/medik8s/node-maintenance-operator:wao
  ```
##### Scripted way to sync operands into WAO - make update-operand-manifests
We have a make target that can help to sync the operand manifests and set its images.
1. Edit [operands.yaml](/operands.yaml)
   - Ensure you have a local checkout of the operand repo at the branch you want
2. Run `make update-operand-manifests`
   - This will copy the operand's config files and update the images to the ones specified in [operands.yaml](/operands.yaml)
   - You can also run `make update-<operand>-manifests` to update only a specific operand's manifests

See [docs/updating-operand-manifests.md](/docs/updating-operand-manifests.md) for more information.

### How do I deploy today?
You can deploy using the `dev-olm-deploy` target as the other operators
- ```make dev-olm-deploy```

Or you can walk through a: `make docker-build docker-push bundle-build bundle-push catalog-build catalog-push`
- See [hack/wao-make_and_deploy.sh](/hack/wao-make_and_deploy.sh) as a script to walk through above.
- and for cleanup see [hack/wao-purge.sh](/hack/wao-purge.sh)
- There are also OLMv1 variants if you are interested
  - [hack/olmv1-make-and-deploy-wao.sh](/hack/olmv1-make-and-deploy-wao.sh)
  - [hack/olmv1-purge-wao.sh](/hack/olmv1-purge-wao.sh)

**Before you deploy WAO to your cluster you need to uninstall any existing medik8s operators.**
After you have WAO running on your cluster you need to enable the components you want to use.
- See [hack/enable_all.sh](/hack/enable_all.sh)

## Upgrade Scenario
The upgrade scenario is still being tested, the expected workflow is:
1. Put Cluster into maintenance window
2. Ensure nothing is in flight for remediations
3. Pause medik8s operations
4. Backup CRs (kept as a fallback for manual recovery in case of an unexpected issue)
5. Uninstall existing medik8s operators (keep CRDs/CRs)
6. Install WAO
7. Enable components that match was installed/enabled on cluster prior
8. Cluster exists maintenance window
