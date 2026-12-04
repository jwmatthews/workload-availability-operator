# Configuring the Workload Availability Operator

Configure which components the Workload Availability Operator (WAO) runs, the
resources of their managers, monitoring and permissions for custom remediation
providers.

<!-- module: concept -->
## About the WorkloadAvailabilityConfig resource

You configure WAO through one cluster-scoped resource,
`WorkloadAvailabilityConfig/cluster`. WAO creates it at startup with every
component disabled.

- The resource must be named `cluster`. The API rejects any other name.
- If you delete the resource, WAO creates a new one with every component disabled
  the next time the WAO manager starts.
- The short name is `wac`, for example `oc get wac cluster`.

The resource resembles the following YAML file:

```yaml
apiVersion: workloadavailability.medik8s.io/v1alpha1
kind: WorkloadAvailabilityConfig
metadata:
  name: cluster
spec:
  components:
    nodeHealthCheck:
      enabled: true
      manager:
        resources:
          requests:
            cpu: 100m
            memory: 128Mi
          limits:
            cpu: 500m
            memory: 512Mi
    selfNodeRemediation:
      enabled: true
    storageBasedRemediation:
      enabled: false
    fenceAgentsRemediation:
      enabled: false
    machineDeletionRemediation:
      enabled: false
    nodeMaintenance:
      enabled: false
```

- `spec.components.<key>.enabled`: Set to `true` to run the component. The
  default is `false`.
- `spec.components.<key>.manager.resources`: Optional CPU and memory requests
  and limits for the component manager container.

The `status` reports the result for each component. See the
[WorkloadAvailabilityConfig API reference](reference/workloadavailabilityconfig-api.md)
for every field.

<!-- module: procedure -->
## Enable or disable a component

You can enable or disable a component at any time by editing
`WorkloadAvailabilityConfig/cluster`.

### Before you begin

- Install the OpenShift CLI (`oc`) if you use the CLI.
- Log in as a user with `cluster-admin` privileges.
- Before you disable a component, confirm that it has no active work. Disabling
  a component while it remediates a node or drains a node for maintenance leaves
  that work unfinished. Check for requests of the component:

  | Component | Command |
  | --- | --- |
  | Node Health Check | `oc get nodehealthcheck -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.unhealthyNodes[*].remediations[*].resource.name}{"\n"}{end}'` (the second column must be empty for every policy) |
  | Self Node Remediation | `oc get selfnoderemediation -A` |
  | Storage-Based Remediation | `oc get storagebasedremediation -A` |
  | Fence Agents Remediation | `oc get fenceagentsremediation -A` |
  | Machine Deletion Remediation | `oc get machinedeletionremediation -A` |
  | Node Maintenance | `oc get nodemaintenance` |

  Check the remediation records of a `NodeHealthCheck`, not only its phase. A
  policy with a pause request shows `Paused`, and a disabled policy shows
  `Disabled`, even while a remediation that it started is still in progress.

  > **WARNING:** Node Health Check keeps watching nodes until you disable it. If
  > a node becomes unhealthy between the check and the change, NHC can start a
  > remediation that stays unfinished after NHC stops. Disable NHC when the
  > cluster is healthy, and check the remediation records again right after the
  > change. If a record appeared, enable NHC again and let the remediation
  > finish.

  <!-- TODO(#88): document the pause sequence (wait, pause, re-check) once it is
       settled. A paused NHC does not finish running remediations. -->

### Procedure

To change a component by using the web console:

1. Navigate to **Operators → Installed Operators** and click **Workload
   Availability Operator**.
2. Click the **Workload Availability Config** tab, then click `cluster`.
3. Use the **Enabled** switch of the component, or edit `enabled` in the
   **YAML** tab, and click **Save**.

To change a component by using the CLI, run `oc patch`. For example, to disable
Fence Agents Remediation:

```terminal
$ oc patch workloadavailabilityconfig cluster --type merge \
    -p '{"spec":{"components":{"fenceAgentsRemediation":{"enabled":false}}}}'
```

### Result

- Check the component status:

  ```terminal
  $ oc get workloadavailabilityconfig cluster \
      -o jsonpath='{range .status.components[*]}{.name}{"\t"}{.phase}{"\t"}{.retainedResources}{"\n"}{end}'
  ```

  - An enabled component shows `Progressing` and then `Available`.
  - A disabled Self Node Remediation or Storage-Based Remediation component
    shows `Progressing` while its manager and then its node agents stop, then
    `Disabled` or `DisableIncomplete`.
  - Other disabled components change to `Disabled` or `DisableIncomplete`
    right away. Their manager pods can still be terminating for a short time. To confirm that they are
    gone, check the pods:

    ```terminal
    $ oc get pods -n openshift-workload-availability
    ```
  - A disabled component shows `DisableIncomplete` if configuration resources
    or requests of the component remain. `retainedResources` lists them. See
    [What happens when you disable a component](#what-happens-when-you-disable-a-component).

  For example, disabling Self Node Remediation took about 10 seconds:
  `Progressing` while the manager and then the node agents stopped, then
  `DisableIncomplete` because `self-node-remediation-config` remained.

<!-- module: reference -->
## What happens when you disable a component

Disabling a component stops it. It does not undo what the component did, and it
does not delete what the component created.

When you disable a component, WAO:

1. Deletes the component manager Deployment and the other objects that WAO
   created for it, such as Services and ConfigMaps.
2. For Self Node Remediation and Storage-Based Remediation only: waits for the
   manager pods to stop, then deletes the node agent daemon sets and waits for
   the agent pods to stop. SNR agents are removed from the installation
   namespace. SBR agents are removed from every namespace.

For the other components, WAO does not wait for the manager pods. The component
status can show `Disabled` or `DisableIncomplete` while those pods are still
terminating.

WAO does not delete:

- Configuration and template resources, such as `SelfNodeRemediationConfig`,
  `SelfNodeRemediationTemplate`, `FenceAgentsRemediationTemplate` or
  `StorageBasedRemediationConfig`.
- Other objects that the component created, such as the SNR certificate Secret
  or SBR shared storage.
- Remediation and maintenance requests, and their effects on nodes.

| Component | What remains and what to watch for |
| --- | --- |
| Node Health Check | `NodeHealthCheck` policies remain but nothing evaluates them. A policy whose status shows a remediation cannot be deleted, and its selector and templates cannot be changed, until NHC is enabled again. |
| Self Node Remediation | `self-node-remediation-config`, the templates and the certificate Secret remain. A `SelfNodeRemediation` in progress keeps its finalizer, and taints that SNR placed on a node stay. |
| Storage-Based Remediation | The `StorageBasedRemediationConfig` and its shared storage remain. A `StorageBasedRemediation` in progress keeps its finalizer. |
| Fence Agents Remediation | Templates and credential Secrets remain. A `FenceAgentsRemediation` in progress keeps its finalizer. A fencing action already sent to a management interface is not reversed. |
| Machine Deletion Remediation | Templates remain. A Machine deletion already requested continues in the Machine API. |
| Node Maintenance | An active `NodeMaintenance` keeps its node cordoned. Nothing drains or uncordons the node until NMO is enabled again. |

WAO continues to validate `NodeHealthCheck`, `SelfNodeRemediationConfig`,
`SelfNodeRemediationTemplate`, `SelfNodeRemediation`, `FenceAgentsRemediation`,
`FenceAgentsRemediationTemplate` and `NodeMaintenance` resources while their
component is disabled. You can create these resources, but no controller acts on
them until you enable the component.

WAO reports some of what remains in `status.components[].retainedResources`,
and sets the component phase to `DisableIncomplete`:

- Configuration resources that own node agents: `SelfNodeRemediationConfig` and
  `StorageBasedRemediationConfig`.
- Requests of the component, anywhere in the cluster, such as an active
  `NodeMaintenance`.

`retainedResources` does not list templates, Secrets or other objects. For
example, after you disable SNR, the `SelfNodeRemediationTemplate` resources and
the `self-node-remediation-certificates` Secret remain but are not listed.

<!-- module: procedure -->
## Clean up resources that remain after disabling a component

To remove a component completely, let its requests finish while the component is
enabled, then disable it, then delete its remaining configuration and template
resources.

Requests, such as a `SelfNodeRemediation` or a `NodeMaintenance`, have finalizers
that only the running component removes. Configuration and template resources
have no finalizers, so you can delete them after the component is disabled. WAO
still validates them, because it serves the admission webhooks in both states.

### Before you begin

- Log in as a user with `cluster-admin` privileges.
- The component is enabled and has no requests. If you already disabled it and
  `retainedResources` lists a request, enable the component again and let it
  finish the request.

### Procedure

1. Confirm that the component has no active work. Use the commands in
   [Enable or disable a component](#enable-or-disable-a-component).
2. Disable the component. For example, for Self Node Remediation:

   ```terminal
   $ oc patch workloadavailabilityconfig cluster --type merge \
       -p '{"spec":{"components":{"selfNodeRemediation":{"enabled":false}}}}'
   ```

   Wait until the component shows `Disabled` or `DisableIncomplete`.
3. Delete the remaining resources of the component. For example, for Self Node
   Remediation:

   ```terminal
   $ oc delete selfnoderemediationtemplate --all -n openshift-workload-availability
   $ oc delete selfnoderemediationconfig self-node-remediation-config -n openshift-workload-availability
   $ oc delete secret self-node-remediation-certificates -n openshift-workload-availability
   ```

   Before you delete a template, make sure that no `NodeHealthCheck` or
   `MachineHealthCheck` refers to it. Deleting `self-node-remediation-config`
   prints `Warning: The default configuration is deleted, Self Node Remediation is now disabled`;
   this is expected.

### Result

- The component shows phase `Disabled` and no `retainedResources`. WAO checks
  retained resources periodically, so the phase can take about a minute to
  change after you delete them.

Do not delete the configuration of a component that you have just enabled.
SNR, for example, creates its default configuration and template up to a minute
after the component becomes `Available`, so a deletion in that window can be
undone by SNR's own startup.

<!-- module: procedure -->
## Configure component manager resources

You can set the CPU and memory requests and limits of each component manager
container. WAO supports CPU and memory only.

### Before you begin

- Log in as a user with `cluster-admin` privileges.

### Procedure

1. Edit `WorkloadAvailabilityConfig/cluster` and set
   `spec.components.<key>.manager.resources`. For example, to set the resources
   of the Node Health Check manager:

   ```yaml
   spec:
     components:
       nodeHealthCheck:
         enabled: true
         manager:
           resources:
             requests:
               cpu: 100m
               memory: 128Mi
             limits:
               cpu: 500m
               memory: 512Mi
   ```

   - `requests` and `limits`: Each has optional `cpu` and `memory` fields.
   - Values are Kubernetes quantities, such as `"500m"`, `1`, `128Mi` or `1Gi`.

   You can set only the values that you want to change. For example, the
   following setting changes only the CPU request and keeps the packaged values
   for the others:

   ```yaml
   manager:
     resources:
       requests:
         cpu: 150m
   ```

2. Save the change.

### Result

- The manager Deployment of the component shows the new values:

  ```terminal
  $ oc get deployment node-healthcheck-controller-manager -n openshift-workload-availability \
      -o jsonpath='{.spec.template.spec.containers[?(@.name=="manager")].resources}{"\n"}'
  ```

Notes:

- Resource settings do not enable a component. WAO stores them while the
  component is disabled, and applies them when you enable it.
- To restore the packaged value of an entry, remove your override.
- The effective values combine your overrides with the packaged defaults. A
  request must not be greater than its limit. For example, a memory limit of
  `32Mi` alone conflicts with a packaged memory request of `64Mi`. Lower the
  request as well.
- WAO rejects negative values and an effective request greater than its limit.
  It reports the problem in the component `Degraded` status and keeps the last
  valid Deployment. If the component was not running before, for example
  because you enabled it with invalid settings, WAO creates no Deployment until
  you correct the settings. While any component is `Degraded`, the top-level
  `Available` condition of `WorkloadAvailabilityConfig/cluster` is `False`, even
  if the other components are healthy. For example:

  ```terminal
  spec.components.storageBasedRemediation.manager.resources.requests.memory: effective request 64Mi exceeds effective limit 32Mi
  ```

- The API rejects values that are not Kubernetes quantities, and the strings
  `"true"` and `"false"` for `enabled`.

Packaged manager defaults in this WAO release:

| Component | CPU request | CPU limit | Memory request | Memory limit |
| --- | --- | --- | --- | --- |
| Node Health Check | `100m` | none | `20Mi` | none |
| Self Node Remediation | `20m` | none | `110Mi` | none |
| Storage-Based Remediation | `10m` | `500m` | `64Mi` | `128Mi` |
| Fence Agents Remediation | `10m` | `500m` | `64Mi` | `512Mi` |
| Machine Deletion Remediation | `100m` | `100m` | `64Mi` | `128Mi` |
| Node Maintenance | `100m` | `200m` | `20Mi` | `100Mi` |

<!-- TODO(Q11): regenerate this table from internal/operands/manifests/*/objects.yaml
     for each release. Values above are from the current development branch. -->

<!-- module: concept -->
## Configure monitoring

The Node Health Check component exposes Prometheus metrics for remediation
activity. No manual configuration is needed. When you enable NHC, its manager:

- Labels the `openshift-workload-availability` namespace with
  `openshift.io/cluster-monitoring=true` for platform Prometheus discovery.
- Creates the `ServiceMonitor` `node-healthcheck-controller-manager-metrics-monitor`
  with TLS client certificate authentication.

### Result

- In the web console, navigate to **Observe → Targets**. The NHC target shows
  **Up** within a few minutes. You can then query the metrics.
- From the CLI, check that the `ServiceMonitor` exists:

  ```terminal
  $ oc get servicemonitor -n openshift-workload-availability
  ```

  Example output:

  ```terminal
  NAME                                                  AGE
  node-healthcheck-controller-manager-metrics-monitor   15s
  ```

The namespace label stays when you disable NHC or uninstall WAO.

<!-- module: procedure -->
## Grant access for a custom remediation provider

A remediation provider other than the built-in components can supply its own
remediation template for `NodeHealthCheck`. Both the NHC manager and the WAO
admission webhook need permission to read the provider's templates.

### Before you begin

- Log in as a user with `cluster-admin` privileges.
- Know the API group and plural resource name of the provider's template kind.

### Procedure

1. Create a `ClusterRole` with the label
   `rbac.ext-remediation/aggregate-to-ext-remediation: "true"` that grants read
   access to the template resource. For example, for templates in the
   `remediation.example.com` group:

   ```yaml
   apiVersion: rbac.authorization.k8s.io/v1
   kind: ClusterRole
   metadata:
     name: example-remediation-templates
     labels:
       rbac.ext-remediation/aggregate-to-ext-remediation: "true"
   rules:
   - apiGroups: ["remediation.example.com"]
     resources: ["exampleremediationtemplates"]
     verbs: ["get", "list", "watch"]
   ```

   Kubernetes adds the rules of every role with this label to the NHC
   aggregate role and to the WAO aggregate role,
   `workload-availability-operator-remediation-providers`.

   > **IMPORTANT:** Kubernetes copies all rules of the labeled role, including
   > any permission to write remediation requests. Review the complete role of a
   > provider before you install it. The WAO webhook itself needs only `list` on
   > the template resource.

2. Wait a few seconds for Kubernetes to update the aggregate roles before you
   create a `NodeHealthCheck` that uses the provider.

### Result

- The WAO manager can list the templates. Set `wao_namespace` to
  `openshift-workload-availability` and run:

  ```terminal
  $ wao_account=$(oc -n "$wao_namespace" get deployment workload-availability-operator-controller-manager \
      -o jsonpath='{.spec.template.spec.serviceAccountName}')
  $ oc auth can-i list exampleremediationtemplates.remediation.example.com --all-namespaces \
      --as="system:serviceaccount:${wao_namespace}:${wao_account}"
  ```

  The output is `yes`.

When a `NodeHealthCheck` uses the same template kind more than once in
`escalatingRemediations`, every template object of that kind in the cluster must
have the annotation `remediation.medik8s.io/multiple-templates-support`.
Otherwise, admission rejects the policy with `duplicate template kind`. The
templates that Self Node Remediation creates already carry this annotation.

<!-- module: reference -->
## Configure the components

The components keep their configuration resources and fields. Enable the
component in WAO first, then configure it as described in the existing
Workload Availability for Red Hat OpenShift documentation:

| Component | Configuration resources | Existing documentation |
| --- | --- | --- |
| Node Health Check | `NodeHealthCheck` | Create a node health check; Use cases for the Node Health Check Operator |
| Self Node Remediation | `SelfNodeRemediationConfig`, `SelfNodeRemediationTemplate` | Configure the Self Node Remediation Operator |
| Storage-Based Remediation | `StorageBasedRemediationConfig`, `StorageBasedRemediationTemplate` | Configure the Storage-Based Remediation Operator |
| Fence Agents Remediation | `FenceAgentsRemediationTemplate` and credential Secrets | Configure the Fence Agents Remediation Operator |
| Machine Deletion Remediation | `MachineDeletionRemediationTemplate` | Configure the Machine Deletion Remediation Operator |
| Node Maintenance | `NodeMaintenance` | Set a node to maintenance mode |

## Related information

- [WorkloadAvailabilityConfig API reference](reference/workloadavailabilityconfig-api.md)
- [Component reference](reference/component-reference.md)
- [Troubleshooting the Workload Availability Operator](troubleshooting.md)
