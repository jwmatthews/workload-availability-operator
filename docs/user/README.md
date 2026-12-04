# Workload Availability Operator documentation for cluster administrators

These documents explain how to install, upgrade, configure and troubleshoot the
Workload Availability Operator (WAO) on Red Hat OpenShift. They are written for a
cluster administrator with `cluster-admin` privileges.

> **Draft.** This is the upstream draft.

Documentation for WAO developers is in the parent [`docs/`](../) directory and the
repository [README](../../README.md).

## Reading order

| Document | Read it when you want to |
| --- | --- |
| [About the Workload Availability Operator](about.md) | Understand what WAO is and what changes compared to the separate operators |
| [Installing the Workload Availability Operator](installing.md) | Install WAO on a cluster that has no medik8s operators, and enable components |
| [Upgrading from the separate operators](upgrading.md) | Move a cluster from the six separately installed 5.8 operators to WAO |
| [Updating the Workload Availability Operator](updating.md) | Update an installed WAO to a newer WAO release |
| [Configuring the Workload Availability Operator](configuring.md) | Enable or disable components, set manager resources, configure monitoring and custom remediation providers |
| [Uninstalling the Workload Availability Operator](uninstalling.md) | Remove WAO from a cluster |
| [Troubleshooting the Workload Availability Operator](troubleshooting.md) | Diagnose installation, component, admission and deletion problems |
| [Frequently asked questions](faq.md) | Find short answers to common questions |

Reference:

- [WorkloadAvailabilityConfig API reference](reference/workloadavailabilityconfig-api.md)
- [Component reference](reference/component-reference.md)

Upstream only (temporary documentation until WAO has been published):

- [Build and add a WAO catalog](upstream-only/adding-the-catalog.md). Use this until
  a published WAO catalog is available.

## What these documents do not cover

The components that WAO installs keep their APIs and behavior. Creating a
`NodeHealthCheck`, configuring Self Node Remediation, writing a
`FenceAgentsRemediationTemplate`, setting up Storage-Based Remediation and
placing a node in maintenance work as they did with the separate operators. For
those tasks, see the existing Workload Availability for Red Hat OpenShift
documentation. The [component reference](reference/component-reference.md) maps
each component to its configuration resources.
