# WorkloadAvailabilityConfig API reference

`WorkloadAvailabilityConfig` configures the Workload Availability Operator (WAO).

| Property | Value |
| --- | --- |
| API group and version | `workloadavailability.medik8s.io/v1alpha1` |
| Kind | `WorkloadAvailabilityConfig` |
| Scope | Cluster |
| Short name | `wac` |
| Allowed name | `cluster` only. WAO creates it at startup. |

<!-- Source: api/v1alpha1/workloadavailabilityconfig_types.go. Keep in sync. -->

<!-- module: reference -->
## Spec

| Field | Type | Description |
| --- | --- | --- |
| `spec.components` | object | Which components WAO runs. Every component defaults to disabled. |
| `spec.components.<key>` | object | One component. `<key>` is one of `nodeHealthCheck`, `selfNodeRemediation`, `storageBasedRemediation`, `fenceAgentsRemediation`, `machineDeletionRemediation`, `nodeMaintenance`. |
| `spec.components.<key>.enabled` | boolean | Runs the component when `true`. The default is `false`. Disabling removes the component manager and the objects that WAO created for it. Agents, configuration and other resources that the component created can remain. Complete active maintenance or remediation before disabling. |
| `spec.components.<key>.manager` | object | Optional settings for the component manager container. |
| `spec.components.<key>.manager.resources.requests.cpu` | quantity | Minimum CPU, for example `100m` or `1`. |
| `spec.components.<key>.manager.resources.requests.memory` | quantity | Minimum memory, for example `128Mi` or `1Gi`. |
| `spec.components.<key>.manager.resources.limits.cpu` | quantity | Maximum CPU. |
| `spec.components.<key>.manager.resources.limits.memory` | quantity | Maximum memory. |

Quantities are Kubernetes resource quantities written as a string or an integer,
at most 32 characters, with an exponent of at most three digits. Omitted values
keep the packaged defaults. Resource settings do not enable a component. WAO
checks the effective values when the component is enabled.

<!-- module: reference -->
## Status

| Field | Description |
| --- | --- |
| `status.observedGeneration` | The configuration generation that WAO last processed. |
| `status.installNamespace` | The namespace where WAO installs the component managers. |
| `status.conditions` | `Available`, `Progressing` and `Degraded`. See [Conditions](#conditions). |
| `status.components[]` | One entry for each component. See [Component status](#component-status). |
| `status.releaseSet[]` | The image of each component in this WAO release, as `name` and `image` pairs. |

### Conditions

| Condition | Status and reason | Meaning |
| --- | --- | --- |
| `Available` | `True`, `AsExpected` | Reconciliation succeeded. This includes the case where every component is disabled. It does not mean that workloads are protected. |
| `Available` | `True`, `DisableIncomplete` | Reconciliation succeeded, but a disabled component still has retained resources. See `status.components`. |
| `Available` | `False`, `Progressing` | A component is starting, stopping or waiting for admission. |
| `Available` | `False`, `Degraded` | See the `Degraded` condition. |
| `Progressing` | `True`, `ComponentsProgressing` | A component rollout, shutdown or admission readiness is pending. |
| `Degraded` | `True`, `ReconcileError` | One or more components failed to reconcile. The message gives the error. |

### Component status

| Field | Description |
| --- | --- |
| `name` | The component key, for example `nodeHealthCheck`. |
| `desiredState` | `Enabled` or `Disabled`, from `spec.components.<key>.enabled`. |
| `phase` | See [Component phases](#component-phases). |
| `deployments[]` | Each manager Deployment, with `name`, `ready`, `readyReplicas` and `desiredReplicas`. |
| `admissionReady` | For Node Health Check, Self Node Remediation, Fence Agents Remediation and Node Maintenance: whether WAO serves their admission webhooks. Not set for other components. |
| `retainedResources[]` | Resources of a disabled component that WAO tracks and that still exist: configuration resources that own node agents (`SelfNodeRemediationConfig`, `StorageBasedRemediationConfig`), and requests that the stopped manager would have reconciled, such as an active `NodeMaintenance`. WAO deletes the SNR and SBR agent daemon sets during a disable; a daemon set appears here only if one owned by such a configuration still exists. Templates and Secrets are not tracked. |
| `message` | Details about the current phase or error. |

### Component phases

| Phase | Meaning |
| --- | --- |
| `Disabled` | The component is disabled, and WAO found no retained resources that it tracks. Templates, Secrets and other objects that the component created can still exist. See [Clean up resources that remain after disabling a component](../configuring.md#clean-up-resources-that-remain-after-disabling-a-component). |
| `Progressing` | The component manager is starting, or its Deployments are ready but WAO is not yet serving the component's admission webhooks (Node Health Check, Self Node Remediation, Fence Agents Remediation and Node Maintenance; see `admissionReady`). For Self Node Remediation and Storage-Based Remediation, also while the manager and node agents are stopping after a disable. |
| `Available` | The component is enabled, its Deployments are ready, and its admission webhooks are served where applicable. |
| `Degraded` | WAO could not reconcile the component. The `message` gives the reason, for example invalid resource settings or an existing object that WAO did not create. |
| `DisableIncomplete` | The component is disabled, but resources that it created remain. They are listed in `retainedResources`. |
