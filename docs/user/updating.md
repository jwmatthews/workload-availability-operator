# Updating the Workload Availability Operator

Update an installed Workload Availability Operator (WAO) to a newer WAO release.
To move from the six separate operators to WAO, see
[Upgrading from the separate operators](upgrading.md) instead.

<!-- module: concept -->
## About Workload Availability Operator updates

WAO is updated through Operator Lifecycle Manager (OLM) in the `stable` channel,
like other operators.

- **All components are updated together.** A WAO release contains one version
  of each component. You cannot update one component on its own.
- **Your configuration is kept.** `WorkloadAvailabilityConfig/cluster` and the
  component resources, such as `NodeHealthCheck` and templates, are not changed
  by an update.
- **Enabled components are restarted.** WAO deploys the new manager image of each
  enabled component. Disabled components stay disabled.
- **Packaged defaults can change.** Manager CPU and memory values that you have
  not overridden follow the defaults of the new release.

<!-- TODO(Q10): state whether restarting component managers during an update is
     safe while a remediation or node maintenance is in progress. If it is not,
     add a "Before you begin" step to wait until no request exists. -->

<!-- module: procedure -->
## Approve a Workload Availability Operator update

If the WAO `Subscription` uses `installPlanApproval: Automatic`, OLM installs
new releases as soon as they are available. If it uses `Manual`, approve each
update.

### Before you begin

- Install the OpenShift CLI (`oc`).
- Log in as a user with `cluster-admin` privileges.

### Procedure

To approve an update by using the web console:

1. Navigate to **Operators → Installed Operators** and click **Workload
   Availability Operator**.
2. Click the **Subscription** tab. If an update is waiting, click
   **Upgrade available**, review the install plan, and click **Approve**.

To approve an update by using the CLI:

1. Find the install plan that is waiting for approval:

   ```terminal
   $ oc get installplan -n openshift-workload-availability
   ```

2. Approve it:

   ```terminal
   $ oc patch installplan <install_plan_name> -n openshift-workload-availability \
       --type merge -p '{"spec":{"approved":true}}'
   ```

### Result

1. The new CSV shows `Succeeded`:

   ```terminal
   $ oc get csv -n openshift-workload-availability
   ```

2. Every enabled component returns to phase `Available`:

   ```terminal
   $ oc get workloadavailabilityconfig cluster \
       -o jsonpath='{range .status.components[*]}{.name}{"\t"}{.phase}{"\n"}{end}'
   ```

<!-- module: procedure -->
## Check which component versions are installed

Each WAO release runs a fixed image for each component. WAO lists them in the
`status.releaseSet` field of `WorkloadAvailabilityConfig/cluster`.

### Procedure

- Run the following command:

  ```terminal
  $ oc get workloadavailabilityconfig cluster \
      -o jsonpath='{range .status.releaseSet[*]}{.name}{"\t"}{.image}{"\n"}{end}'
  ```

  Example output:

  ```terminal
  RELATED_IMAGE_FAR_MANAGER    <registry>/fence-agents-remediation-operator@sha256:...
  RELATED_IMAGE_MDR_MANAGER    <registry>/machine-deletion-remediation-operator@sha256:...
  RELATED_IMAGE_NHC_CONSOLE    <registry>/node-remediation-console@sha256:...
  RELATED_IMAGE_NHC_MANAGER    <registry>/node-healthcheck-operator@sha256:...
  RELATED_IMAGE_NMO_MANAGER    <registry>/node-maintenance-operator@sha256:...
  RELATED_IMAGE_SBR_AGENT      <registry>/storage-based-remediation-agent@sha256:...
  RELATED_IMAGE_SBR_MANAGER    <registry>/storage-based-remediation-operator@sha256:...
  RELATED_IMAGE_SNR_MANAGER    <registry>/self-node-remediation-operator@sha256:...
  ```

  <!-- TODO(Q5): capture from a release build. Decide whether component version
       numbers are also published, for example in the release notes mapping table. -->

## Related information

- [Configuring component manager resources](configuring.md#configure-component-manager-resources)
- [Troubleshooting the Workload Availability Operator](troubleshooting.md)
