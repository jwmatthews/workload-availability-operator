# Installing the Workload Availability Operator

Install the Workload Availability Operator (WAO), then enable the components
that you need, so that you can set up automatic detection and remediation of
node failures.

<!-- module: reference -->
## Before you install the Workload Availability Operator

Check the following before you install WAO.

- **WAO is available in the software catalog.** Run the following command:

  ```terminal
  $ oc get packagemanifest -n openshift-marketplace \
      --field-selector metadata.name=workload-availability-operator \
      -o jsonpath='{range .items[*]}{.status.catalogSource}{"\n"}{end}'
  ```

  The command prints the name of each catalog source that provides WAO, for
  example `redhat-operators`. Use that name as `<catalog_source>` in the CLI
  procedure. <!-- downstream: redhat-operators -->

  Do not read the catalog name from the `CATALOG` column of
  `oc get packagemanifest`. That column shows the display name, such as
  `Red Hat Operators`, not the catalog source name that a `Subscription` needs.
  If the package exists in more than one catalog, the command prints more than
  one line; choose the catalog you want.

  Upstream only: if the command returns `NotFound`, see
  [Build and add a WAO catalog](upstream-only/adding-the-catalog.md).
  <!-- downstream: remove the previous sentence -->

- **No separate medik8s operators are installed.** WAO and the separate Node
  Health Check, Self Node Remediation, Storage-Based Remediation, Fence Agents
  Remediation, Machine Deletion Remediation and Node Maintenance operators
  provide the same custom resource definitions (CRDs). They cannot be installed
  together. Run the following command:

  ```terminal
  $ oc get subscriptions.operators.coreos.com -A \
      -o jsonpath='{range .items[*]}{.spec.name}{"\n"}{end}' \
    | grep -E '^(node-healthcheck-operator|self-node-remediation|storage-based-remediation|fence-agents-remediation|machine-deletion-remediation|node-maintenance-operator)$'
  ```

  If the command prints a package name, do not use this procedure. Follow
  [Upgrading from the separate operators](upgrading.md) instead.

- **Supported versions.** WAO requires Kubernetes 1.29 or later.
  <!-- TODO(Q6): list the supported Red Hat OpenShift versions. -->

- **Permissions that installation grants.** Installing WAO installs the CRDs and
  the role-based access control (RBAC) of all six components, even for
  components that you never enable. These permissions include the use of the
  `privileged` security context constraint (SCC) for the Self Node Remediation
  and Storage-Based Remediation node agents.

- **OpenShift Virtualization.** If OpenShift Virtualization version 4.10 or
  earlier is installed in your cluster, it includes an outdated version of the
  Node Maintenance Operator.

- **Red Hat OpenShift Service on AWS (ROSA).** Because ROSA clusters have
  preinstalled machine health checks, the Node Health Check component cannot
  function in such an environment.

- **Restricted networks.** <!-- TODO(Q7): confirm that every component image is
  listed in the bundle relatedImages and can be mirrored, then link to "Using
  Operator Lifecycle Manager on restricted networks". -->

<!-- module: procedure -->
## Install the Workload Availability Operator by using the web console

You can use the Red Hat OpenShift web console to install WAO.

### Before you begin

- Log in as a user with `cluster-admin` privileges.

### Procedure

1. In the Red Hat OpenShift web console, navigate to **Ecosystem → Software Catalog**.
   On OpenShift 4.x, navigate to **Operators → OperatorHub**.
2. Select **Workload Availability Operator** from the list of available
   Operators, and then click **Install**.
3. Keep the default selection of **Installation mode** and namespace to ensure
   that the Operator is installed to the `openshift-workload-availability`
   namespace.
4. Ensure that **Console plug-in** is set to **Enable**. The plugin provides the
   Node Health Check pages of the web console.
5. Click **Install**.

### Result

To confirm that the installation is successful:

1. Navigate to the **Operators → Installed Operators** page.
2. Check that the Workload Availability Operator is installed in the
   `openshift-workload-availability` namespace and its status is **Succeeded**.
3. Click **Workload Availability Operator**, then the **Workload Availability
   Config** tab. Check that a resource named `cluster` is listed.

If the Operator is not installed successfully:

1. Navigate to the **Operators → Installed Operators** page and inspect the
   **Status** column for any errors or failures.
2. Navigate to the **Workloads → Pods** page and check the logs of the
   `workload-availability-operator-controller-manager` pod in the
   `openshift-workload-availability` project for any reported issues.

<!-- module: procedure -->
## Install the Workload Availability Operator by using the CLI

You can use the OpenShift CLI (`oc`) to install WAO.

### Before you begin

- Install the OpenShift CLI (`oc`).
- Log in as a user with `cluster-admin` privileges.

### Procedure

1. Create a `Namespace` custom resource (CR) for WAO:

   a. Define the `Namespace` CR and save the YAML file, for example,
      `workload-availability-namespace.yaml`:

      ```yaml
      apiVersion: v1
      kind: Namespace
      metadata:
        name: openshift-workload-availability
        annotations:
          openshift.io/node-selector: ""
      ```

      - `openshift.io/node-selector`: An empty value lets node agents run on
        every node, regardless of a cluster-wide default node selector.

   b. To create the `Namespace` CR, run the following command:

      ```terminal
      $ oc create -f workload-availability-namespace.yaml
      ```

2. Create an `OperatorGroup` CR:

   a. Define the `OperatorGroup` CR and save the YAML file, for example,
      `workload-availability-operator-group.yaml`:

      ```yaml
      apiVersion: operators.coreos.com/v1
      kind: OperatorGroup
      metadata:
        name: workload-availability-operator-group
        namespace: openshift-workload-availability
      ```

      - `spec`: Omit `targetNamespaces`. WAO supports only the `AllNamespaces`
        installation mode.

   b. To create the `OperatorGroup` CR, run the following command:

      ```terminal
      $ oc create -f workload-availability-operator-group.yaml
      ```

3. Create a `Subscription` CR:

   a. Define the `Subscription` CR and save the YAML file, for example,
      `workload-availability-subscription.yaml`:

      ```yaml
      apiVersion: operators.coreos.com/v1alpha1
      kind: Subscription
      metadata:
        name: workload-availability-operator
        namespace: openshift-workload-availability
      spec:
        channel: stable
        installPlanApproval: Automatic
        name: workload-availability-operator
        source: <catalog_source>
        sourceNamespace: openshift-marketplace
      ```

      - `channel`: The update channel. WAO publishes the `stable` channel.
      - `installPlanApproval`: With `Automatic`, OLM installs new versions from
        the channel as soon as they are available. With `Manual`, OLM creates an
        install plan for each new version and waits for you to approve it. Use
        `Manual` if you want to control when updates happen.
      - `name`: The package name, `workload-availability-operator`.
      - `source`: The catalog that provides WAO, as shown by
        `oc get packagemanifest workload-availability-operator -n openshift-marketplace`.
        <!-- downstream: redhat-operators -->

   b. To create the `Subscription` CR, run the following command:

      ```terminal
      $ oc create -f workload-availability-subscription.yaml
      ```

### Result

1. Verify that the installation succeeded by inspecting the CSV resource:

   ```terminal
   $ oc get csv -n openshift-workload-availability
   ```

   Example output:

   ```terminal
   NAME                                    DISPLAY                          VERSION   RELEASE   REPLACES   PHASE
   workload-availability-operator.v5.1.0   Workload Availability Operator   5.1.0                          Succeeded
   ```

   <!-- Captured from a development build on OpenShift 5.0, with the development
        version suffix removed. TODO: recapture from the release catalog. -->

   The output can also list other operators that are installed for all
   namespaces. Operator Lifecycle Manager (OLM) copies their CSVs into every
   namespace. To show only WAO, add `| grep workload-availability-operator`.

2. Verify that the WAO manager is running:

   ```terminal
   $ oc get deployment workload-availability-operator-controller-manager -n openshift-workload-availability
   ```

   Example output:

   ```terminal
   NAME                                                READY   UP-TO-DATE   AVAILABLE   AGE
   workload-availability-operator-controller-manager   2/2     2            2           2m
   ```

3. Verify that WAO created the `WorkloadAvailabilityConfig` resource. WAO
   creates it when its manager starts, a few seconds after the CSV reaches
   `Succeeded`. If the command returns `NotFound`, wait a few seconds and run it
   again:

   ```terminal
   $ oc get workloadavailabilityconfig cluster
   ```

   Example output:

   ```terminal
   NAME      AVAILABLE   PROGRESSING   DEGRADED
   cluster   True        False         False
   ```

   `Available` is `True` when WAO has finished reconciling. It does not mean
   that workloads are protected. Every component is still disabled.

<!-- module: procedure -->
## Enable components

After you install WAO, every component is disabled. Enable the components that
you need by editing `WorkloadAvailabilityConfig/cluster`.

Enabling a component can have immediate effects on your nodes:

| Component | What happens when you enable it |
| --- | --- |
| Node Health Check | The NHC manager and the console plugin start. Nothing is remediated until you create a `NodeHealthCheck` resource. |
| Self Node Remediation | The SNR manager starts. Within about a minute, it creates the `self-node-remediation-config` configuration and the `self-node-remediation-automatic-strategy-template` remediation template, and starts **privileged node agents** (`self-node-remediation-ds`) on every node, including control plane nodes. |
| Storage-Based Remediation | The SBR manager starts. Node agents start only after you create a `StorageBasedRemediationConfig`. |
| Fence Agents Remediation | The FAR manager starts. Fencing requires a `FenceAgentsRemediationTemplate` and fence agent credentials that you create. |
| Machine Deletion Remediation | The MDR manager starts. It deletes a Machine only when a remediation request exists. |
| Node Maintenance | The NMO manager starts. It cordons and drains a node only when you create a `NodeMaintenance` resource. |

### Before you begin

- Install the OpenShift CLI (`oc`) if you use the CLI.
- Log in as a user with `cluster-admin` privileges.

### Procedure

To enable components by using the web console:

1. Navigate to **Operators → Installed Operators** and click **Workload
   Availability Operator**.
2. Click the **Workload Availability Config** tab, then click `cluster`.
3. Click the **YAML** tab, set `enabled: true` for each component that you
   want to enable, and click **Save**. You can also use the **Enabled** switch
   of each component in the form view.

To enable components by using the CLI, run `oc patch` with the components that
you want to enable. The following examples show common combinations.

- Node Health Check with Self Node Remediation:

  ```terminal
  $ oc patch workloadavailabilityconfig cluster --type merge \
      -p '{"spec":{"components":{"nodeHealthCheck":{"enabled":true},"selfNodeRemediation":{"enabled":true}}}}'
  ```

- Node Health Check with Fence Agents Remediation:

  ```terminal
  $ oc patch workloadavailabilityconfig cluster --type merge \
      -p '{"spec":{"components":{"nodeHealthCheck":{"enabled":true},"fenceAgentsRemediation":{"enabled":true}}}}'
  ```

- Node Maintenance only:

  ```terminal
  $ oc patch workloadavailabilityconfig cluster --type merge \
      -p '{"spec":{"components":{"nodeMaintenance":{"enabled":true}}}}'
  ```

The resource after enabling Node Health Check and Self Node Remediation
resembles the following YAML file:

```yaml
apiVersion: workloadavailability.medik8s.io/v1alpha1
kind: WorkloadAvailabilityConfig
metadata:
  name: cluster
spec:
  components:
    nodeHealthCheck:
      enabled: true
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
  default is `false`. Use `true` and `false` without quotes.

### Result

1. Check the phase of each component:

   ```terminal
   $ oc get workloadavailabilityconfig cluster \
       -o jsonpath='{range .status.components[*]}{.name}{"\t"}{.phase}{"\n"}{end}'
   ```

   Example output:

   ```terminal
   nodeHealthCheck              Available
   selfNodeRemediation          Available
   storageBasedRemediation      Disabled
   fenceAgentsRemediation       Disabled
   machineDeletionRemediation   Disabled
   nodeMaintenance              Disabled
   ```

   <!-- Captured from a development build. -->

   The status can take a few seconds to change after the patch. A component
   shows `Progressing` while its manager starts. It becomes
   `Available` when its Deployments are ready and, for NHC, SNR, FAR and NMO,
   when WAO is ready to serve their admission webhooks.

2. Check that the component managers are running:

   ```terminal
   $ oc get deployment -n openshift-workload-availability
   ```

   Example output:

   ```terminal
   NAME                                                READY   UP-TO-DATE   AVAILABLE   AGE
   node-healthcheck-controller-manager                 2/2     2            2           10s
   node-healthcheck-node-remediation-console-plugin    1/1     1            1           10s
   self-node-remediation-controller-manager            2/2     2            2           9s
   workload-availability-operator-controller-manager   2/2     2            2           37s
   ```

   <!-- Captured from a development build. -->

3. If you enabled Self Node Remediation, verify its configuration, template and
   node agents. SNR creates them about 20 seconds after the component becomes
   `Available`:

   ```terminal
   $ oc get selfnoderemediationconfig -n openshift-workload-availability
   $ oc get selfnoderemediationtemplate -n openshift-workload-availability
   $ oc get daemonset self-node-remediation-ds -n openshift-workload-availability
   ```

   Example output:

   ```terminal
   NAME                           AGE
   self-node-remediation-config   16s
   NAME                                                AGE
   self-node-remediation-automatic-strategy-template   6s
   NAME                       DESIRED   CURRENT   READY   UP-TO-DATE   AVAILABLE   NODE SELECTOR   AGE
   self-node-remediation-ds   6         6         6       6            6           <none>          15s
   ```

   The daemon set reports one ready pod for each node.

<!-- module: concept -->
## Next steps

The components work as they did when installed separately. Continue with the
existing Workload Availability for Red Hat OpenShift documentation:

- Create a `NodeHealthCheck` to detect unhealthy nodes.
- Configure the Self Node Remediation Operator custom resource.
- Configure a `FenceAgentsRemediationTemplate` and fence agent credentials.
- Create a `StorageBasedRemediationConfig`.
- Set a node to maintenance mode.

To change component settings later, see
[Configuring the Workload Availability Operator](configuring.md).

## Related information

- [About the Workload Availability Operator](about.md)
- [Component reference](reference/component-reference.md)
- [Troubleshooting the Workload Availability Operator](troubleshooting.md)
