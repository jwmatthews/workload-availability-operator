# About the Workload Availability Operator

The Workload Availability Operator (WAO) installs and manages the six workload
availability components as one operator. Learn what WAO does, what stays the
same and what changes compared to installing each operator separately.

<!-- module: concept -->
## What the Workload Availability Operator is

Earlier releases delivered six separate operators. Each operator had its own
Operator Lifecycle Manager (OLM) package, subscription, cluster service version
(CSV) and update cycle.

WAO replaces the six packages with one package, `workload-availability-operator`.
WAO installs each of the six as a *component*. You choose which components to
run. Each component runs the same controller and provides the same APIs as the
separate operator did.

| Component | Purpose | WAO key | API group |
| --- | --- | --- | --- |
| Node Health Check (NHC) | Detects unhealthy nodes and creates remediation requests from a remediation template | `nodeHealthCheck` | `remediation.medik8s.io` |
| Self Node Remediation (SNR) | Remediates unhealthy nodes with node agents that reboot their own node | `selfNodeRemediation` | `self-node-remediation.medik8s.io` |
| Storage-Based Remediation (SBR) | Detects failures and fences nodes through shared storage and node agents | `storageBasedRemediation` | `storage-based-remediation.medik8s.io` |
| Fence Agents Remediation (FAR) | Fences nodes by running fence agents against their management interfaces | `fenceAgentsRemediation` | `fence-agents-remediation.medik8s.io` |
| Machine Deletion Remediation (MDR) | Remediates nodes by deleting their Machine so the Machine API replaces it | `machineDeletionRemediation` | `machine-deletion-remediation.medik8s.io` |
| Node Maintenance (NMO) | Cordons and drains a node when you request maintenance | `nodeMaintenance` | `nodemaintenance.medik8s.io` |

<!-- module: concept -->
## How the Workload Availability Operator works

1. You install WAO from the software catalog. OLM installs the WAO manager, the
   custom resource definitions (CRDs) of all six components, and the permissions
   that the components need.
2. WAO creates one cluster-scoped `WorkloadAvailabilityConfig` resource named
   `cluster`. Every component in it is disabled.
3. You enable the components you need by editing `WorkloadAvailabilityConfig/cluster`.
4. For each enabled component, WAO deploys the component manager in the
   `openshift-workload-availability` namespace. The component then works as the
   separate operator did. For example, NHC watches the `NodeHealthCheck`
   resources that you create.
5. When you disable a component, WAO removes its manager. Resources that the
   component created, such as configuration resources, remain. See
   [What happens when you disable a component](configuring.md#what-happens-when-you-disable-a-component).

WAO reports the state of each component in the `status` of
`WorkloadAvailabilityConfig/cluster`.

<!-- TODO: add a simplified administrator diagram based on docs/images/WAO_High_Level.svg -->

<!-- module: concept -->
## What stays the same

- The component APIs, including `NodeHealthCheck`, `SelfNodeRemediationConfig`,
  `FenceAgentsRemediationTemplate`, `StorageBasedRemediationConfig` and
  `NodeMaintenance`. Their fields and behavior do not change.
- The installation namespace, `openshift-workload-availability`.
- The names of the component manager Deployments, except for SBR. See the
  [component reference](reference/component-reference.md).
- The remediation flow: NHC detects an unhealthy node, creates a remediation
  request from a template, and a remediation component fences and recovers the
  node.
- The NHC console plugin and the component metrics.

<!-- module: concept -->
## What is different from the separate operators

- **One operator, one version.** You install, update and uninstall one
  operator. All components are updated together. You cannot update one
  component on its own or select a different component image.
- **Nothing runs until you enable it.** After installation, every component is
  disabled. WAO does not create a remediation policy, remediation request,
  configuration resource or node agent until you enable a component.
- **All CRDs and permissions are installed up front.** OLM installs the CRDs and
  permissions of all six components when you install WAO, even for components
  that you never enable. The permissions include the use of the `privileged`
  security context constraint (SCC) for the SNR and SBR node agents.
- **Admission is served by WAO.** The WAO manager serves the admission webhooks
  for NHC, SNR, FAR and NMO resources, whether those components are enabled or
  not. WAO never changes the failure policy of a webhook.
- **WAO and the separate operators cannot be installed together.** They provide
  the same CRDs. To move from the separate operators to WAO, follow
  [Upgrading from the separate operators](upgrading.md).
- **WAO does not take over existing objects.** If an object that WAO needs to
  create already exists and was not created by WAO, WAO reports the conflict and
  does not change the object.

<!-- module: concept -->
## Lifecycle

WAO follows one release cadence for all six components.

<!-- TODO(Q6): state the WAO release cadence and the supported OpenShift versions.
     This replaces the "Rolling Stream" statement of each separate operator. -->

## Related information

- [Installing the Workload Availability Operator](installing.md)
- [Configuring the Workload Availability Operator](configuring.md)
- [Component reference](reference/component-reference.md)
