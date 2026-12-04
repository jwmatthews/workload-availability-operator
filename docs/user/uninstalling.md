# Uninstalling the Workload Availability Operator

Remove the Workload Availability Operator (WAO) and its components from a
cluster.

<!-- module: concept -->
## About uninstalling the Workload Availability Operator

Uninstalling WAO removes the operator and the component managers. Plan the
order carefully:

- **Finish active work first.** If a remediation or node maintenance is in
  progress when its component stops, nothing completes it. A node can stay
  cordoned or tainted, and request resources keep their finalizers.
- **Decide whether to keep your configuration.** In the web console, the
  **Delete all operand instances for this operator** option deletes the custom
  resources (CRs) of **all six components**, including your `NodeHealthCheck`
  policies, templates and configurations. Leave it cleared if you plan to
  reinstall WAO or the separate operators and want to keep them.
- **Some objects remain after uninstallation.** Operator Lifecycle Manager (OLM)
  does not delete the cluster roles, the cluster role binding and the service
  account that the WAO bundle ships outside its cluster service version (CSV).
  The components also leave objects that they created at runtime. The procedure
  includes steps to remove them. The separate operators leave the same objects
  when they are uninstalled.
- **WAO keeps admission running until it is removed.** The WAO manager serves
  the admission webhooks for Node Health Check, Self Node Remediation, Fence
  Agents Remediation and Node Maintenance resources. Delete those resources
  before you remove WAO if you want to delete them at all.

<!-- module: procedure -->
## Uninstall the Workload Availability Operator by using the CLI

### Before you begin

- Install the OpenShift CLI (`oc`).
- Log in as a user with `cluster-admin` privileges.
- Confirm that no remediation or node maintenance is in progress:

  ```terminal
  $ oc get selfnoderemediation,fenceagentsremediation,machinedeletionremediation,storagebasedremediation -A
  $ oc get nodemaintenance
  ```

### Procedure

1. Optional: to remove your configuration, delete the component CRs while the
   components are still enabled, so that they can remove their finalizers. See
   [Clean up resources that remain after disabling a component](configuring.md#clean-up-resources-that-remain-after-disabling-a-component).

2. Disable every component:

   ```terminal
   $ oc patch workloadavailabilityconfig cluster --type merge \
       -p '{"spec":{"components":{"nodeHealthCheck":{"enabled":false},"selfNodeRemediation":{"enabled":false},"storageBasedRemediation":{"enabled":false},"fenceAgentsRemediation":{"enabled":false},"machineDeletionRemediation":{"enabled":false},"nodeMaintenance":{"enabled":false}}}}'
   ```

   Wait until every component shows `Disabled` or `DisableIncomplete`:

   ```terminal
   $ oc get workloadavailabilityconfig cluster \
       -o jsonpath='{range .status.components[*]}{.name}{"\t"}{.phase}{"\n"}{end}'
   ```

3. Delete the configuration resource. Its finalizer removes any remaining objects
   that WAO created:

   ```terminal
   $ oc delete workloadavailabilityconfig cluster
   ```

4. Record the name of the WAO CSV. You need it in step 7:

   ```terminal
   $ wao_csv=$(oc get subscriptions.operators.coreos.com workload-availability-operator \
       -n openshift-workload-availability -o jsonpath='{.status.installedCSV}')
   $ echo "$wao_csv"
   ```

5. Delete the WAO `Subscription` and CSV:

   ```terminal
   $ oc delete subscriptions.operators.coreos.com workload-availability-operator -n openshift-workload-availability
   $ oc delete csv "$wao_csv" -n openshift-workload-availability
   ```

6. Delete the WAO remediation provider ClusterRoleBinding first, and then its
   ClusterRole:

   ```terminal
   $ oc delete clusterrolebinding workload-availability-operator-remediation-providers --ignore-not-found
   $ oc delete clusterrole workload-availability-operator-remediation-providers --ignore-not-found
   ```

   Delete the binding first. A remaining binding could grant permissions to a
   future service account with the same name.

7. Delete the cluster roles and the cluster role binding that the WAO bundle
   ships outside the CSV. OLM labels them with the CSV name but does not delete
   them:

   ```terminal
   $ oc get clusterrole,clusterrolebinding -l olm.owner="$wao_csv"
   $ oc delete clusterrole,clusterrolebinding -l olm.owner="$wao_csv"
   ```

   These include the `*-ext-remediation` and `*-metrics-reader` roles of the
   components, the Storage-Based Remediation roles, and the
   `sbr-operator-sbr-agent-rolebinding` binding. Delete the binding: a remaining
   binding grants its role to any future service account with the same name.

8. Delete the Storage-Based Remediation agent service account:

   ```terminal
   $ oc delete serviceaccount sbr-operator-sbr-agent -n openshift-workload-availability --ignore-not-found
   ```

9. Delete the objects that the components created at runtime:

   ```terminal
   $ oc delete consoleplugin node-remediation-console-plugin --ignore-not-found
   $ oc delete clusterrolebinding,clusterrole node-healthcheck-operator-aggregation --ignore-not-found
   $ oc delete secret self-node-remediation-certificates -n openshift-workload-availability --ignore-not-found
   $ oc delete namespace medik8s-leases --ignore-not-found
   ```

   If you installed the Fence Agents Remediation credentials Secrets yourself,
   delete them as well.

   Self Node Remediation agents also leave two annotations on every node. They
   have no effect without SNR. To remove them:

   ```terminal
   $ oc annotate nodes --all is-reboot-capable.self-node-remediation.medik8s.io- \
       self-node-remediation.medik8s.io/watchdog-timeout-
   ```

10. Optional: delete the OperatorGroup and the namespace. If you plan to install
    WAO again, you can keep them; a later installation reuses them. Do not create
    a second OperatorGroup in the same namespace.

    > **WARNING:** Deleting the namespace deletes everything in it, including
    > templates, configurations and Secrets that you kept in step 1, such as
    > fence agent credentials. If you plan to reinstall WAO or the separate
    > operators with your configuration, keep the namespace, or back up those
    > objects first.

    Before you delete them, confirm that no other operator uses the namespace or
    its OperatorGroup. The following command must return no Subscriptions:

    ```terminal
    $ oc get subscriptions.operators.coreos.com -n openshift-workload-availability
    ```

    ```terminal
    $ oc delete operatorgroup --all -n openshift-workload-availability
    $ oc delete namespace openshift-workload-availability
    ```

11. Optional: to remove the component CRDs and every remaining CR, delete the
    CRDs. This deletes all `NodeHealthCheck`, template, configuration and request
    resources in the cluster.

    ```terminal
    $ oc get crd -o name | grep -E '\.(remediation|self-node-remediation|storage-based-remediation|fence-agents-remediation|machine-deletion-remediation|nodemaintenance|workloadavailability)\.medik8s\.io$'
    ```

    Review the list, then delete the CRDs it shows with `oc delete`.

### Result

- No WAO CSV remains:

  ```terminal
  $ oc get csv -n openshift-workload-availability | grep workload-availability-operator
  ```

- No cluster role or binding of the WAO bundle remains:

  ```terminal
  $ oc get clusterrole,clusterrolebinding -l olm.owner="$wao_csv"
  ```

- No component manager or agent remains:

  ```terminal
  $ oc get deployment,daemonset -n openshift-workload-availability
  ```

- No node is left cordoned or tainted by a component:

  ```terminal
  $ oc get nodes -o custom-columns=NAME:.metadata.name,UNSCHEDULABLE:.spec.unschedulable,TAINTS:.spec.taints[*].key
  ```

<!-- module: procedure -->
## Uninstall the Workload Availability Operator by using the web console

### Before you begin

- Log in as a user with `cluster-admin` privileges.
- Confirm that no remediation or node maintenance is in progress, as described
  in [Before you begin](#before-you-begin) of the CLI procedure.
- Complete steps 1 to 4 of the CLI procedure:
  - Disable every component, for example with the **Enabled** switches in the
    **Workload Availability Config** tab, and wait for each component to show
    `Disabled` or `DisableIncomplete`.
  - Delete `WorkloadAvailabilityConfig/cluster` while WAO is still running, so
    that its finalizer can complete. If you uninstall WAO first, nothing
    processes that finalizer.
  - Record the name of the WAO CSV for step 7.

### Procedure

1. Navigate to **Operators → Installed Operators**.
2. Click the **Options** menu of **Workload Availability Operator** and select
   **Uninstall Operator**.
3. Leave **Delete all operand instances for this operator** cleared unless you
   want to delete the CRs of all six components.
4. Click **Uninstall**.
5. Complete steps 6 to 11 of the CLI procedure.

### Result

- The **Installed Operators** page no longer lists the Workload Availability
  Operator.

## Related information

- [What happens when you disable a component](configuring.md#what-happens-when-you-disable-a-component)
- [Troubleshooting: deletion and uninstallation](troubleshooting.md#deletion-and-uninstallation)
