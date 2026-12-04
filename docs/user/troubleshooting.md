# Troubleshooting the Workload Availability Operator

Troubleshoot and fix Workload Availability Operator (WAO) installation, component
and admission issues by gathering diagnostic data, checking the WAO status and
logs, and following the resolutions for common issues.

<!-- module: procedure -->
## Gather data about the Workload Availability Operator

You can gather debugging information by using the `oc adm must-gather` command
with the medik8s must-gather image.

### Before you begin

- Install the OpenShift CLI (`oc`).
- Log in as a user with `cluster-admin` privileges.

### Procedure

- Run the following command:

  ```terminal
  $ oc adm must-gather --image=quay.io/medik8s/must-gather
  ```

  <!-- downstream: use the downstream must-gather image -->

### Result

The command takes about two minutes. The output includes:

- The `openshift-workload-availability` namespace, with current and previous logs
  of every pod, including both WAO manager pods.
- Every medik8s custom resource definition (CRD) and every resource of those
  CRDs, including `WorkloadAvailabilityConfig/cluster` with its status, in
  `cluster-scoped-resources/workloadavailability.medik8s.io/workloadavailabilityconfigs/cluster.yaml`.

<!-- module: procedure -->
## Check the Workload Availability Operator and component status

WAO reports the state of each component in `WorkloadAvailabilityConfig/cluster`.
Start here for most issues.

### Procedure

1. View the overall conditions:

   ```terminal
   $ oc get workloadavailabilityconfig cluster
   ```

   Example output:

   ```terminal
   NAME      AVAILABLE   PROGRESSING   DEGRADED
   cluster   True        False         False
   ```

2. View the status of each component:

   ```terminal
   $ oc get workloadavailabilityconfig cluster -o yaml
   ```

   The status of a component resembles the following YAML:

   ```yaml
   status:
     components:
     - name: selfNodeRemediation
       desiredState: Disabled
       phase: DisableIncomplete
       admissionReady: true
       retainedResources:
       - self-node-remediation.medik8s.io/v1alpha1 SelfNodeRemediationConfig openshift-workload-availability/self-node-remediation-config
       message: '[manager removed; configs or native objects it would reconcile remain and need the component''s own procedure]'
   ```

   <!-- Captured from a development build. -->

   | Field | Meaning |
   | --- | --- |
   | `desiredState` | `Enabled` or `Disabled`, from `spec.components.<key>.enabled` |
   | `phase` | `Disabled`, `Progressing`, `Available`, `Degraded` or `DisableIncomplete` |
   | `deployments` | Each manager Deployment with its ready and desired replicas |
   | `admissionReady` | For NHC, SNR, FAR and NMO: whether WAO serves their admission webhooks |
   | `retainedResources` | Resources that remain after the component was disabled |
   | `message` | Details about the current phase or error |

   See the [API reference](reference/workloadavailabilityconfig-api.md#status) for
   the meaning of each phase and condition.

3. Check the WAO manager logs. The WAO manager runs two replicas. Only the
   leader reconciles components; both replicas serve admission webhooks. Show the
   logs of both pods, each line prefixed with its pod name:

   ```terminal
   $ oc logs -n openshift-workload-availability \
       -l app.kubernetes.io/name=workload-availability-operator --prefix --tail=-1
   ```

   `oc logs deployment/<name>` shows only one pod, which might not be the
   leader. To find the leader, check the holder of each lease:

   ```terminal
   $ oc get lease -n openshift-workload-availability \
       -o custom-columns=NAME:.metadata.name,HOLDER:.spec.holderIdentity
   ```

4. Check the logs of a component manager. NHC, SNR, SBR and FAR also run two
   replicas, so use the lease holder from the previous step, or a label selector.
   For example:

   ```terminal
   $ oc logs -n openshift-workload-availability <leader_pod_name> -c manager
   ```

   The [component reference](reference/component-reference.md) lists the
   Deployment name and replica count of each component.

<!-- module: reference -->
## Installation and upgrade

### The WAO installation fails because the CRDs are owned by another operator

Issue
: The WAO cluster service version (CSV) does not reach `Succeeded`, and OLM
  reports that a CRD is already owned by another CSV.

Resolution
: A separate medik8s operator is still installed. WAO and the separate operators
  cannot be installed together. Remove the separate operators by following
  [Upgrading from the separate operators](upgrading.md). Check the remaining
  owners with:

  ```terminal
  $ oc get csv -A -o json \
      | jq -r '.items[] | select(.status.reason != "Copied")
               | .metadata.namespace as $ns | .metadata.name as $csv
               | (.spec.customresourcedefinitions.owned // [])[]
               | "\($ns)/\($csv) owns \(.name)"' | grep medik8s.io
  ```

  The `select` filter skips the copies of `AllNamespaces` CSVs that OLM places in
  every namespace. Without it, each owning CSV is listed once for each namespace.

### The Subscription never installs the operator

Issue
: The WAO `Subscription` stays without an installed CSV, and no install plan is
  created. The `Subscription` conditions show no error.

Resolution
: Check the OperatorGroups in the namespace:

  ```terminal
  $ oc get operatorgroup -n openshift-workload-availability \
      -o jsonpath='{range .items[*]}{.metadata.name}: {.status.conditions[*].reason}{"\n"}{end}'
  ```

  If more than one OperatorGroup exists, OLM reports
  `MultipleOperatorGroupsFound` on each and installs nothing. This happens when
  an OperatorGroup is created in a namespace that already has one, for example
  when two installation methods use different OperatorGroup names.
  Delete the extra OperatorGroup. The installation then continues within about a
  minute.

### A component is Degraded with "refusing to adopt it"

Issue
: A component shows phase `Degraded` with a message such as
  `Deployment openshift-workload-availability/self-node-remediation-controller-manager exists and is not managed by workload-availability-operator; refusing to adopt it`.

Resolution
: An object with the same name already exists, usually left over from a separate
  operator installation. WAO never takes over an object that it did not create.
  Confirm that the object is a leftover and that no other operator uses it, then
  delete it. WAO creates its own object on the next reconciliation, and the
  component returns to `Available` within about a minute.

  While the component is `Degraded`, the top-level `Available` condition of
  `WorkloadAvailabilityConfig/cluster` is `False`, even if the other components
  are healthy.

### Restoring a backed-up resource fails

Issue
: `oc apply` of a backed-up resource fails because its `apiVersion` is not
  served, or a server-side dry run reports unknown or invalid fields.

Resolution
: Compare the versions that the CRD serves with the `apiVersion` in the backup:

  ```terminal
  $ oc get crd <crd_name> -o jsonpath='{range .spec.versions[*]}{.name}{" served="}{.served}{"\n"}{end}'
  ```

  Update the backup to a served version and remove fields that the CRD no longer
  has. See [Restore and verify the configuration](upgrading.md#restore-and-verify-the-configuration).

### A NodeHealthCheck cannot find its remediation template after the upgrade

Issue
: A restored `NodeHealthCheck` reports that its remediation template does not
  exist.

Resolution
: The separate operators ran in a different namespace, and the templates were
  restored into `openshift-workload-availability`. Update the `namespace` of
  `remediationTemplate` and of each `escalatingRemediations` entry to the
  namespace where the template now exists.

<!-- module: reference -->
## Component lifecycle

### A component stays Progressing after you enable it

Issue
: A component stays in phase `Progressing` with the message
  `waiting for operand Deployments and admission certificates`.

Resolution
: Check the component manager Deployment and pods:

  ```terminal
  $ oc get deployment,pods -n openshift-workload-availability
  ```

  Look for image pull errors, pending pods or failing readiness probes. For NHC,
  SNR, FAR and NMO, also check `admissionReady`. If it is `false`, check the WAO
  manager logs for webhook server or certificate errors.

### A component stays Progressing after you disable it

Issue
: A disabled Self Node Remediation or Storage-Based Remediation component (the
  only components that report `Progressing` during a disable) stays in phase
  `Progressing` with the message
  `waiting for manager Deployments and pods to terminate before removing agents`
  or `waiting for agent DaemonSets and pods to terminate`.

Resolution
: A pod is still terminating. This often happens when a node agent pod runs on a
  node that is `NotReady`, for example a node that was just fenced. Find the pod:

  ```terminal
  $ oc get pods -A -o wide | grep -E 'self-node-remediation|sbr-agent|controller-manager' | grep -v Running
  ```

  Wait for the node to recover. If the node is permanently gone, follow the
  standard procedure for removing a failed node, which releases its pods.

### A component shows DisableIncomplete

Issue
: A disabled component shows phase `DisableIncomplete`, and the top-level
  `Available` condition has reason `DisableIncomplete`.

Resolution
: Resources that the component created remain. Read `retainedResources` to see
  them. This is expected when configuration resources such as
  `self-node-remediation-config` remain. To remove them, follow
  [Clean up resources that remain after disabling a component](configuring.md#clean-up-resources-that-remain-after-disabling-a-component).
  If `retainedResources` lists a remediation or `NodeMaintenance` request,
  enable the component again so that it can finish the work.

  WAO checks retained resources periodically. After you delete them, the phase
  can take about a minute to change to `Disabled`.

### A component is Degraded because of its resource settings

Issue
: A component shows phase `Degraded` with a message such as
  `spec.components.storageBasedRemediation.manager.resources.requests.memory: effective request 64Mi exceeds effective limit 32Mi`.

Resolution
: The combination of your overrides and the packaged defaults is invalid. WAO
  keeps the last valid Deployment; if the component was not running before, no
  Deployment exists until you fix the settings. Correct the values in
  `spec.components.<key>.manager.resources`. See
  [Configure component manager resources](configuring.md#configure-component-manager-resources).

<!-- module: reference -->
## Admission

### A NodeHealthCheck is rejected with "duplicate template kind"

Issue
: Creating or updating a `NodeHealthCheck` that uses the same template kind more
  than once in `escalatingRemediations` fails with `duplicate template kind`.

Resolution
: Admission lists every template object of that kind and requires the
  `remediation.medik8s.io/multiple-templates-support` annotation on each. The
  same message appears when WAO lacks permission to list the templates of a
  custom provider.

  1. Check that WAO can list the templates:

     ```terminal
     $ wao_namespace=openshift-workload-availability
     $ wao_account=$(oc -n "$wao_namespace" get deployment workload-availability-operator-controller-manager \
         -o jsonpath='{.spec.template.spec.serviceAccountName}')
     $ oc auth can-i list <plural>.<api_group> --all-namespaces \
         --as="system:serviceaccount:${wao_namespace}:${wao_account}"
     ```

     If the output is `no`, grant access as described in
     [Grant access for a custom remediation provider](configuring.md#grant-access-for-a-custom-remediation-provider).

  2. If the output is `yes`, check that every template object of that kind has
     the annotation. The templates that Self Node Remediation creates already
     carry it; templates that you create must carry it too.

### Deleting a NodeHealthCheck is rejected while NHC is disabled

Issue
: Deleting a `NodeHealthCheck`, or changing its selector or templates, fails
  because a remediation is running, although Node Health Check is disabled.

Resolution
: The policy status still shows a remediation, and no controller updates that
  status while NHC is disabled. Enable Node Health Check again and let it finish.
  The component `message` names the affected policy. If you are sure that no
  remediation is in progress, remove `status.unhealthyNodes` with a patch to the
  status subresource:

  ```terminal
  $ oc patch nodehealthcheck <name> --subresource=status --type=json \
      -p '[{"op":"remove","path":"/status/unhealthyNodes"}]'
  ```

### Every change to NHC, SNR, FAR or NMO resources is rejected

Issue
: Every create, update or delete of `NodeHealthCheck`, Self Node Remediation,
  Fence Agents Remediation or `NodeMaintenance` resources fails with an error
  that the webhook could not be called.

Resolution
: The WAO manager serves these webhooks, and most of them use the `Fail` failure
  policy. If the WAO manager is not running, the API server rejects the
  requests. Restore the WAO manager:

  ```terminal
  $ oc get deployment workload-availability-operator-controller-manager -n openshift-workload-availability
  $ oc get pods -n openshift-workload-availability -l app.kubernetes.io/name=workload-availability-operator
  ```

  The WAO manager runs two replicas. Each replica serves admission; one is the
  leader that reconciles. Check for image pull errors and pod events. Do not change the webhook failure
  policy to `Ignore`. Doing so lets invalid or unsafe resources through.

<!-- module: reference -->
## Deletion and uninstallation

### WorkloadAvailabilityConfig/cluster stays in Terminating

Issue
: After `oc delete workloadavailabilityconfig cluster`, the resource stays in
  `Terminating`.

Resolution
: The WAO finalizer waits for component managers and node agents to stop. Check
  the component phases and messages in the status. A node agent pod on a
  `NotReady` node can hold the deletion. See
  [A component stays Progressing after you disable it](#a-component-stays-progressing-after-you-disable-it).
  Do not remove the finalizer by hand while WAO is running.

### The namespace stays in Terminating

Issue
: After you delete the `openshift-workload-availability` namespace,
  it stays in `Terminating`.

Resolution
: A component resource with a finalizer still exists in the namespace, and the
  controller that would remove the finalizer is gone. A terminating namespace
  does not accept new objects, so you cannot reinstall WAO into it to let the
  controllers finish.

  To prevent this, uninstall WAO in the documented order instead of deleting the
  namespace. See [Uninstalling the Workload Availability Operator](uninstalling.md).

  To recover, remove the remaining finalizers by hand.

  > **WARNING:** A finalizer lets a controller finish its work before an object
  > is deleted. Removing it by hand skips that work. For a remediation or
  > maintenance request, a node can stay cordoned, tainted or powered off, and a
  > remediation can stay unfinished. Remove a finalizer only after you have
  > confirmed that the affected node is healthy, or after you have accepted the
  > risk.

  1. Find the resources that block the deletion:

     ```terminal
     $ oc get namespace openshift-workload-availability \
         -o jsonpath='{range .status.conditions[*]}{.type}: {.message}{"\n"}{end}'
     ```

     The `NamespaceContentRemaining` and `NamespaceFinalizersRemaining`
     conditions name the remaining resource types and finalizers.

  2. List the remaining resources of each named type, with their finalizers.
     For example:

     ```terminal
     $ oc get selfnoderemediation -n openshift-workload-availability \
         -o custom-columns=NAME:.metadata.name,FINALIZERS:.metadata.finalizers
     ```

  3. For a remediation or maintenance request, check the node that it names. The
     request name is usually the node name. Confirm that the node is `Ready`,
     and note any cordon or taint that you need to remove later.

  4. Remove the finalizers of each remaining resource:

     ```terminal
     $ oc patch <resource_type> <name> -n openshift-workload-availability \
         --type merge -p '{"metadata":{"finalizers":null}}'
     ```

     If the patch fails with `failed calling webhook`, a WAO admission webhook
     registration remains, but nothing serves it. This can happen when the WAO
     cluster service version still exists but its manager cannot run. List the
     registrations that OLM created for this namespace, with the cluster service
     version that owns each one:

     ```terminal
     $ oc get validatingwebhookconfiguration,mutatingwebhookconfiguration \
         -l olm.owner.namespace=openshift-workload-availability -L olm.owner
     ```

     The `OLM.OWNER` column shows the owner, for example
     `workload-availability-operator.v5.1.0`. Use the name from this column; the
     cluster service version itself might already be deleted. Delete only the
     registrations that WAO owns, and only if the WAO manager is gone. Leave the
     registrations of any other operator. Then repeat the patch:

     ```terminal
     $ oc delete validatingwebhookconfiguration,mutatingwebhookconfiguration \
         -l olm.owner=<wao_csv_name>,olm.owner.namespace=openshift-workload-availability
     ```

  5. Check that the namespace is gone, then remove any cordon or taint that the
     stopped component left. See
     [A node stays cordoned or tainted after a component was disabled](#a-node-stays-cordoned-or-tainted-after-a-component-was-disabled).

### A node stays cordoned or tainted after a component was disabled

Issue
: After you disable Node Maintenance or a remediation component, a node stays
  unschedulable or keeps a taint such as `node.kubernetes.io/out-of-service`.

Resolution
: The component was disabled while it was working on the node. Enable the
  component again so that it finishes the work and removes the cordon or taint.
  If you cannot enable it, and you have confirmed that the node is healthy,
  remove the cordon or taint manually:

  ```terminal
  $ oc adm uncordon <node_name>
  $ oc adm taint nodes <node_name> <taint_key>-
  ```

<!-- module: reference -->
## Troubleshooting the components

The component-specific troubleshooting in the existing Workload Availability for
Red Hat OpenShift documentation still applies, with these changes:

- Confirm first that the component is enabled and `Available` in
  `WorkloadAvailabilityConfig/cluster`.
- The Storage-Based Remediation manager Deployment is
  `sbr-operator-controller-manager`.
- The Storage-Based Remediation CRDs define no short names. Use
  `oc get storagebasedremediation -A` to list remediation requests and
  `oc get storagebasedremediationconfig -A` to list configurations.
- Leftover resources after removal are covered by
  [Uninstalling the Workload Availability Operator](uninstalling.md) and
  [Clean up resources that remain after disabling a component](configuring.md#clean-up-resources-that-remain-after-disabling-a-component).

## Related information

- [Frequently asked questions](faq.md)
- [WorkloadAvailabilityConfig API reference](reference/workloadavailabilityconfig-api.md)
