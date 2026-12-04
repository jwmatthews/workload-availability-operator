# Component reference

The components that the Workload Availability Operator (WAO) installs, with the
resources that an administrator works with. All components run in the
`openshift-workload-availability` namespace.

<!-- Sources: internal/components/*.go, internal/operands/manifests/*/objects.yaml,
     bundle/manifests/*.yaml. Keep in sync for each release. -->

<!-- module: reference -->
## Components at a glance

| Component | WAO key | Manager Deployment (replicas) | Node agents | Admission served by WAO |
| --- | --- | --- | --- | --- |
| Node Health Check (NHC) | `nodeHealthCheck` | `node-healthcheck-controller-manager` (2), plus the console plugin `node-healthcheck-node-remediation-console-plugin` (1) | None | Yes |
| Self Node Remediation (SNR) | `selfNodeRemediation` | `self-node-remediation-controller-manager` (2) | Daemon set `self-node-remediation-ds` on every node, including control plane nodes, created when SNR is enabled | Yes |
| Storage-Based Remediation (SBR) | `storageBasedRemediation` | `sbr-operator-controller-manager` (2) | Agent daemon set, created for each `StorageBasedRemediationConfig` | No admission webhooks |
| Fence Agents Remediation (FAR) | `fenceAgentsRemediation` | `fence-agents-remediation-controller-manager` (2) | None | Yes |
| Machine Deletion Remediation (MDR) | `machineDeletionRemediation` | `machine-deletion-remediation-controller-manager` (1) | None | No admission webhooks |
| Node Maintenance (NMO) | `nodeMaintenance` | `node-maintenance-operator-controller-manager` (1) | None | Yes |

The WAO manager itself is the Deployment
`workload-availability-operator-controller-manager`, with two replicas. Only the
leader of each manager reconciles. All WAO replicas serve admission webhooks.

<!-- module: reference -->
## Custom resource definitions

| Component | Kind | Scope | Short names |
| --- | --- | --- | --- |
| NHC | `NodeHealthCheck` | Cluster | `nhc` |
| SNR | `SelfNodeRemediationConfig` | Namespaced | `snrc`, `snrconfig` |
| SNR | `SelfNodeRemediationTemplate` | Namespaced | `snrt`, `snrtemplate`, `snremediationtemplate` |
| SNR | `SelfNodeRemediation` | Namespaced | `snr`, `snremediation` |
| SBR | `StorageBasedRemediationConfig` | Namespaced | None |
| SBR | `StorageBasedRemediationTemplate` | Namespaced | None |
| SBR | `StorageBasedRemediation` | Namespaced | None |
| FAR | `FenceAgentsRemediationTemplate` | Namespaced | `fartemplate` |
| FAR | `FenceAgentsRemediation` | Namespaced | `far` |
| MDR | `MachineDeletionRemediationTemplate` | Namespaced | `mdrt` |
| MDR | `MachineDeletionRemediation` | Namespaced | `mdr` |
| NMO | `NodeMaintenance` | Cluster | `nm` |
| WAO | `WorkloadAvailabilityConfig` | Cluster | `wac` |

`SelfNodeRemediation`, `StorageBasedRemediation`, `FenceAgentsRemediation`,
`MachineDeletionRemediation` and `NodeMaintenance` are *requests*: each one
represents work in progress on a node.

<!-- module: reference -->
## What each component creates

| Component | Created when you enable it | Created later |
| --- | --- | --- |
| NHC | Manager, console plugin (`ConsolePlugin` `node-remediation-console-plugin`), metrics `ServiceMonitor`, the `openshift.io/cluster-monitoring=true` namespace label, the `node-healthcheck-operator-aggregation` cluster role, the `medik8s-leases` namespace | Remediation requests, from the template of a `NodeHealthCheck` you create |
| SNR | Manager, `self-node-remediation-config`, `self-node-remediation-automatic-strategy-template`, the `self-node-remediation-certificates` Secret, node agents | Remediation requests are created by NHC or a machine health check |
| SBR | Manager | Node agents and shared storage, when you create a `StorageBasedRemediationConfig` |
| FAR | Manager | Nothing until you create a `FenceAgentsRemediationTemplate` and NHC creates a request |
| MDR | Manager | Nothing until NHC creates a request |
| NMO | Manager | Cordon and drain, when you create a `NodeMaintenance` |

<!-- module: reference -->
## Admission webhooks served by WAO

The WAO manager serves these webhooks whether the component is enabled or not.

| Webhook | Type | Failure policy |
| --- | --- | --- |
| `vnodehealthcheck.kb.io` | Validating | `Fail` |
| `vselfnoderemediationconfig.kb.io` | Validating | `Fail` |
| `vselfnoderemediationtemplate.kb.io` | Validating | `Fail` |
| `mselfnoderemediationtemplate.kb.io` | Mutating | `Fail` |
| `vselfnoderemediation.kb.io` | Validating | `Ignore` |
| `vfenceagentsremediation.kb.io` | Validating | `Fail` |
| `mfenceagentsremediation.kb.io` | Mutating | `Fail` |
| `vfenceagentsremediationtemplate.kb.io` | Validating | `Fail` |
| `mfenceagentsremediationtemplate.kb.io` | Mutating | `Fail` |
| `vnodemaintenance.kb.io` | Validating | `Fail` |

The failure policies are the same as in the separate operators. WAO does not
change them.
