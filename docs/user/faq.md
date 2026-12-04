# Frequently asked questions

Short answers to common questions about the Workload Availability Operator
(WAO). Each answer links to the full topic.

<!-- module: reference -->
## General

### Why is there one operator instead of six?

One operator gives you one installation, one update and one version for all
workload availability components. The components themselves do not change.
See [About the Workload Availability Operator](about.md).

### Does WAO change how remediation or node maintenance works?

No. WAO runs the same component controllers with the same APIs. `NodeHealthCheck`,
the remediation templates and `NodeMaintenance` behave as they did with the
separate operators.

### Do I have to use all six components?

No. Every component is disabled after installation. Enable only the components
that you need. See [Enable components](installing.md#enable-components).

### Why do CRDs and permissions exist for components that I have not enabled?

Operator Lifecycle Manager (OLM) installs the custom resource definitions (CRDs)
and permissions of all six components when you install WAO. Enabling a
component only starts its manager.

### Why does WAO need access to the privileged SCC when SNR and SBR are disabled?

The Self Node Remediation and Storage-Based Remediation node agents need the
`privileged` security context constraint (SCC). OLM grants all component
permissions at installation, whether you enable those components or not. No
privileged pod runs until you enable SNR, or enable SBR and create a
`StorageBasedRemediationConfig`.

### `WorkloadAvailabilityConfig/cluster` shows Available. Are my workloads protected?

Not necessarily. `Available` means that WAO has finished reconciling, even when
every component is disabled. Workloads are protected only when you enable the
components you need and configure them, for example by creating a
`NodeHealthCheck`.

### How do I find which component versions my WAO release runs?

Read `status.releaseSet` of `WorkloadAvailabilityConfig/cluster`. See
[Check which component versions are installed](updating.md#check-which-component-versions-are-installed).

### Can I update one component without the others, or use a different component image?

No. A WAO release contains one version of each component. No setting overrides a
component image.

<!-- module: reference -->
## Installation

### Can I install WAO and a separate operator side by side?

No. They provide the same CRDs, so OLM cannot install both. To move to WAO, see
[Upgrading from the separate operators](upgrading.md).

### Can I install WAO in a namespace other than `openshift-workload-availability`?

<!-- TODO(Q3): state the supported answer. -->
Install WAO in `openshift-workload-availability`, the default namespace.

### Can I install WAO with an OwnNamespace or SingleNamespace operator group?

No. WAO supports only the `AllNamespaces` installation mode. Create the
`OperatorGroup` without `targetNamespaces`.

### Does WAO work on Red Hat OpenShift Service on AWS (ROSA)?

The Node Health Check component cannot function on ROSA, because ROSA clusters
have preinstalled machine health checks.

### Does WAO support restricted networks and OLM v1?

<!-- TODO(Q7): state restricted network support and the OLM v1 support status. -->

<!-- module: reference -->
## Configuration and operations

### Can I create my own WorkloadAvailabilityConfig or rename it?

No. The resource is a singleton named `cluster`, and WAO creates it. Edit the
existing resource. If you manage it with GitOps, manage the object named
`cluster` and expect it to exist already.

### Why do objects remain after I uninstall WAO?

Operator Lifecycle Manager does not delete the cluster roles, cluster role
binding and service account that the WAO bundle ships outside its CSV. The
components also leave objects that they created, such as the
`node-remediation-console-plugin` console plugin. The separate operators behave
the same way. See [Uninstalling the Workload Availability Operator](uninstalling.md)
for the cleanup steps.

### What happens if I delete `WorkloadAvailabilityConfig/cluster`?

WAO disables every component, removes their managers and node agents, and then
removes the resource. When the WAO manager starts again, it creates a new
resource with every component disabled.

### What happens to an active remediation if I disable its component?

It stops where it is. The request keeps its finalizer, and taints or cordons on
the node stay until you enable the component again. Disable a component only
when it has no active work. See
[What happens when you disable a component](configuring.md#what-happens-when-you-disable-a-component).

### Why does WAO show DisableIncomplete after I disabled a component?

Resources that the component created, such as `self-node-remediation-config`,
remain. WAO lists configurations that own node agents, and requests, in
`retainedResources`. Templates and Secrets also remain but are not listed. See
[A component shows DisableIncomplete](troubleshooting.md#a-component-shows-disableincomplete).

### Why do SNR agents keep running for a short time after I disable SNR?

WAO removes the SNR manager first and waits for its pods to stop. Then it
deletes the agent daemon set and waits for the agent pods to stop. The component
shows `Progressing` until this finishes.

### Why can I still create a NodeMaintenance or SelfNodeRemediationConfig while its component is disabled?

WAO serves the admission webhooks for NHC, SNR, FAR and NMO resources in both
states, so these resources are validated. No controller acts on them until you
enable the component.

### Does WAO ever change a webhook failure policy?

No. WAO never changes a webhook failure policy, and never changes `Fail` to
`Ignore`.

### Why did WAO refuse to manage an existing Deployment or Service?

WAO never takes over an object that it did not create. A leftover object from a
separate operator installation causes the message `refusing to adopt it`. See
[A component is Degraded with "refusing to adopt it"](troubleshooting.md#a-component-is-degraded-with-refusing-to-adopt-it).

<!-- module: reference -->
## Upgrade

### Is upgrading from the separate operators an in-place update?

No. You back up your configuration, remove the separate operators, install WAO
and restore the configuration. See [Upgrading from the separate operators](upgrading.md).

### Will my NodeHealthCheck policies, templates and configurations be kept?

Yes, through the backup and restore steps of the upgrade. Remediation and
maintenance requests are not restored.

### Is automatic remediation available during the upgrade?

No. From the moment you delete the CRs until you restore them, no automatic
remediation runs. Perform the upgrade during a maintenance window.

### Can I roll back to the separate operators?

Yes, until WAO reconciles the restored resources. After that, a rollback needs a
manual review. See [Roll back to the separate operators](upgrading.md#roll-back-to-the-separate-operators).

### Is there a tool that automates the upgrade?

<!-- TODO(Q8): link the medik8s CLI upgrade command when it ships. -->
The medik8s CLI project provides scripts that automate the backup, removal,
installation and restore steps.

### I use GitOps. What changes?

Remove the separate operators' Subscriptions and resources from your Git source,
and add WAO, before you start the upgrade. Otherwise, your GitOps tool reinstalls
the separate operators.
