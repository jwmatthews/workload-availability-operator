# Upgrading from the separate operators

Move a cluster from the six separately installed workload availability operators
to the Workload Availability Operator (WAO). You keep your configuration by
backing it up, removing the separate operators, installing WAO and restoring the
configuration.

> **Source of this procedure.** This procedure follows the plan of record in
> [medik8s/.github PR #77](https://github.com/medik8s/.github/pull/77) and the
> [medik8s-cli upgrade scripts](https://github.com/medik8s/medik8s-cli/tree/main/scripts/poc).
> Keep the three aligned when one changes.
>
> This procedure currently differs from both in one way: it pauses new
> remediations before the CRs are deleted and resumes them after the restore.
> [WAO issue #88](https://github.com/medik8s/workload-availability-operator/issues/88)
> tracks aligning the plan of record and the scripts.

<!-- module: concept -->
## About upgrading to the Workload Availability Operator

The upgrade is not an OLM channel update. WAO is a different OLM package that
provides the same custom resource definitions (CRDs) as the separate operators.
OLM cannot install WAO while the separate operators are installed.

The upgrade works as follows:

1. You confirm that no remediation or node maintenance is in progress, then
   pause new remediations.
2. You back up the custom resources (CRs) of the six operators and record which
   operators are installed.
3. You delete the CRs while the separate operators are still running, then
   remove the operators. The CRDs stay on the cluster.
4. You install WAO, enable the components that match the removed operators,
   restore the CRs from the backup and resume remediation.

What is preserved:

- The specifications of your `NodeHealthCheck`, template and configuration
  resources, through the backup and restore.
- The CRDs.
- Secrets in the namespace where the operators were installed, such as fence
  agent credentials. The procedure does not delete them.

What is not preserved:

- Remediation and node maintenance requests. The procedure requires that none
  exist.
- The OLM history of the separate operators.

> **WARNING:** This procedure deletes operators and CRs. From the moment you
> pause remediation until you resume it after the restore, no automatic
> remediation starts on the cluster. Perform the upgrade during a maintenance
> window.

The separate operators map to WAO components as follows:

| Operator | API group | OLM package | WAO component key |
| --- | --- | --- | --- |
| Node Health Check (NHC) | `remediation.medik8s.io` | `node-healthcheck-operator` | `nodeHealthCheck` |
| Self Node Remediation (SNR) | `self-node-remediation.medik8s.io` | `self-node-remediation` | `selfNodeRemediation` |
| Storage-Based Remediation (SBR) | `storage-based-remediation.medik8s.io` | `storage-based-remediation` | `storageBasedRemediation` |
| Fence Agents Remediation (FAR) | `fence-agents-remediation.medik8s.io` | `fence-agents-remediation` | `fenceAgentsRemediation` |
| Machine Deletion Remediation (MDR) | `machine-deletion-remediation.medik8s.io` | `machine-deletion-remediation` | `machineDeletionRemediation` |
| Node Maintenance (NMO) | `nodemaintenance.medik8s.io` | `node-maintenance-operator` | `nodeMaintenance` |

<!-- module: reference -->
## Plan the upgrade

Answer the following questions before you start.

- **Which versions are installed?** <!-- TODO(Q2): state the supported source
  versions, for example 5.8.z. -->
- **Which namespace are the operators installed in?** WAO runs in
  `openshift-workload-availability`. If the separate operators ran in another
  namespace:
  - The namespaced CRs (templates and configurations) are restored into
    `openshift-workload-availability`.
  - Update the `remediationTemplate` and `escalatingRemediations` namespace
    references in each `NodeHealthCheck` before you restore it.
  - Copy Secrets that the configuration refers to, such as FAR credential
    Secrets (for example, `fence-agents-credentials-shared`), into
    `openshift-workload-availability`. The backup does not include Secret
    values.
  <!-- TODO(D2): confirm which source namespaces are supported. -->
- **Do machine health checks use Self Node Remediation?** A
  `SelfNodeRemediationTemplate` that a `MachineHealthCheck` uses lives in
  `openshift-machine-api`. Restore it to that namespace, not to
  `openshift-workload-availability`.
- **Is the cluster managed with GitOps?** Remove the separate operators'
  Subscriptions and CRs from your Git source, and add WAO, before you start.
  Otherwise, a tool such as Argo CD reinstalls the separate operators during the
  upgrade. <!-- TODO(Q9): link the reference GitOps workflow when published. -->
- **Will you use the medik8s CLI?** The CLI automates the backup, removal,
  installation and restore steps. <!-- TODO(Q8, D3): document the CLI path when
  it ships, and decide whether it is the primary path. -->

<!-- module: procedure -->
## Prepare the cluster

Record the current state and confirm that no remediation or node maintenance is
in progress.

### Before you begin

- Install the OpenShift CLI (`oc`) and `jq`.
- Log in as a user with `cluster-admin` privileges.
- Schedule a maintenance window.

### Procedure

1. Confirm that remediation works today, so that you can compare after the
   upgrade. For example, trigger a controlled remediation on a disposable worker
   node and confirm that the node is remediated as expected.

2. Record which operators are installed:

   ```terminal
   $ oc get subscriptions.operators.coreos.com -A
   ```

   The output also lists unrelated operators. The workload availability packages
   are `node-healthcheck-operator`, `self-node-remediation`,
   `storage-based-remediation`, `fence-agents-remediation`,
   `machine-deletion-remediation` and `node-maintenance-operator`.

3. Record the CRs of each API group:

   ```terminal
   $ for g in remediation.medik8s.io self-node-remediation.medik8s.io \
              storage-based-remediation.medik8s.io fence-agents-remediation.medik8s.io \
              machine-deletion-remediation.medik8s.io nodemaintenance.medik8s.io; do
       echo "== $g =="
       for crd in $(oc get crd -o jsonpath="{range .items[?(@.spec.group=='$g')]}{.metadata.name}{' '}{end}"); do
         echo "-- $crd"
         oc get "$crd" -A
       done
     done
   ```

4. Check that no remediation or node maintenance request exists. A cluster that
   did not install all six operators has no CRD for some request kinds, so first
   find the request kinds that exist:

   ```terminal
   $ if crds=$(oc get crd -o name); then
       kinds=$(printf '%s\n' "$crds" \
         | grep -E '/(selfnoderemediations|fenceagentsremediations|machinedeletionremediations|storagebasedremediations|nodemaintenances)\.' \
         | cut -d/ -f2 | paste -sd, -)
       if [ -z "$kinds" ]; then
         echo "No request CRDs exist, so no request can be in progress."
       else
         oc get "$kinds" -A
       fi
     else
       echo "Cannot list CRDs. Fix the error and run the check again."
     fi
   ```

   Wait until the command prints `No resources found` or
   `No request CRDs exist`. Any other output means that requests exist or the
   check failed.

   > **IMPORTANT:** Do not delete these requests to continue. A remediation that
   > is deleted while it is in progress can leave a node cordoned, tainted or only
   > partly recovered.

5. Pause every `NodeHealthCheck`, so that Node Health Check starts no new
   remediation. The command adds the pause request `upgrade-to-wao` and keeps
   any pause requests that already exist:

   ```terminal
   $ if nhcs=$(oc get nodehealthcheck -o name); then
       while read -r nhc; do
         [ -n "$nhc" ] || continue
         pauses=$(oc get "$nhc" -o json \
           | jq -c '(.spec.pauseRequests // []) + ["upgrade-to-wao"] | unique') &&
         oc patch "$nhc" --type merge -p "{\"spec\":{\"pauseRequests\":$pauses}}" || {
           echo "Pausing $nhc failed. Stop, fix the error and run this step again."
           break
         }
       done <<< "$nhcs"
     else
       echo "Cannot list NodeHealthCheck resources. Stop and run this step again."
     fi
   ```

   If NHC is not installed, `oc` reports that the resource type does not
   exist. Skip this step in that case.

   Confirm that each `NodeHealthCheck` shows phase `Paused`:

   ```terminal
   $ oc get nodehealthcheck \
       -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,PAUSE:.spec.pauseRequests
   ```

6. Pause every `MachineHealthCheck` that uses an external remediation template,
   such as a `SelfNodeRemediationTemplate`. Pausing NHC does not stop these
   machine health checks from creating remediation requests. Machine health
   checks without a remediation template do not create medik8s requests; leave
   them running. The command marks each paused machine health check with the
   value `upgrade-to-wao`, and it skips machine health checks that are already
   paused:

   ```terminal
   $ if mhcs=$(oc get machinehealthchecks.machine.openshift.io -A -o json) &&
        targets=$(jq -r '.items[] | select(.spec.remediationTemplate != null)
          | select(.metadata.annotations["cluster.x-k8s.io/paused"] == null)
          | "\(.metadata.namespace) \(.metadata.name)"' <<< "$mhcs"); then
       [ -n "$targets" ] || echo "No machine health check to pause."
       while read -r ns name; do
         [ -n "$name" ] || continue
         oc annotate machinehealthchecks.machine.openshift.io "$name" -n "$ns" \
           cluster.x-k8s.io/paused=upgrade-to-wao || {
           echo "Pausing $ns/$name failed. Stop, fix the error and run this step again."
           break
         }
       done <<< "$targets"
     else
       echo "Cannot list machine health checks. Stop and run this step again."
     fi
   ```

   If the cluster has no Machine API, `oc` reports that the resource type does
   not exist. Skip this step in that case.

7. Run the check from step 4 again. Continue only if it prints
   `No resources found` or `No request CRDs exist`.

   If a request exists, a remediation started before the pause took effect. A
   paused health check does not delete the request of a node that has
   recovered, so the request does not go away while the health checks are
   paused. Resume remediation with the commands in step 5 of
   [Restore and verify the configuration](#restore-and-verify-the-configuration),
   wait until no request exists, and repeat this procedure from step 4.

### Result

- You have a record of the installed operators and CRs.
- No remediation or node maintenance request exists.
- Each `NodeHealthCheck`, and each `MachineHealthCheck` that uses an external
  remediation template, is paused.

<!-- module: procedure -->
## Back up the configuration

Back up the CRs of the six operators and the list of installed operators. You
restore the CRs from this backup after you install WAO.

### Before you begin

- Complete [Prepare the cluster](#prepare-the-cluster).
- Install `tar` and `awk`.

### Procedure

1. Back up the CRs by using one of the following options.

   - **Option 1: medik8s must-gather.** Run the following commands:

     ```terminal
     $ mkdir -p medik8s-backup
     $ oc adm must-gather --image=quay.io/medik8s/must-gather --dest-dir=medik8s-backup/must-gather
     ```

     <!-- downstream: use the downstream must-gather image -->

     The output contains one subdirectory named after the image. In it, the CRs
     are organized as follows:

     | Resource | Location |
     | --- | --- |
     | Cluster-scoped CRs, such as `NodeHealthCheck` and `NodeMaintenance` | `cluster-scoped-resources/<api_group>/<plural>/<name>.yaml` |
     | Namespaced CRs, such as templates and configurations | `namespaces/<namespace>/<api_group>/<plural>/<name>.yaml` |
     | The medik8s CRDs | `cluster-scoped-resources/apiextensions.k8s.io/customresourcedefinitions/<name>.yaml` |

     To list every captured CR, run the following command:

     ```terminal
     $ find medik8s-backup/must-gather -type f -name '*.yaml' \
         \( -path '*/cluster-scoped-resources/*medik8s.io/*' -o -path '*/namespaces/*medik8s.io/*' \)
     ```

   - **Option 2: `oc get`.** Export the CRs of each kind to YAML. For example:

     ```terminal
     $ mkdir -p medik8s-backup
     $ oc get nodehealthcheck -o yaml > medik8s-backup/nhc.yaml
     $ oc get selfnoderemediationconfig,selfnoderemediationtemplate -A -o yaml > medik8s-backup/snr.yaml
     ```

     Repeat for the configuration and template kinds of every API group in the
     mapping table.

2. Remove runtime fields from the backed-up YAML files: `status`,
   `metadata.ownerReferences`, `metadata.uid`, `metadata.resourceVersion`,
   `metadata.creationTimestamp`, `metadata.generation`, `metadata.managedFields`,
   `metadata.finalizers` and the `kubectl.kubernetes.io/last-applied-configuration`
   annotation.

   For files created with option 2, you can use `yq` version 4:

   ```terminal
   $ for f in medik8s-backup/*.yaml; do
       yq -i 'del(.items[].status, .items[].metadata.ownerReferences, .items[].metadata.uid,
         .items[].metadata.resourceVersion, .items[].metadata.creationTimestamp,
         .items[].metadata.generation, .items[].metadata.managedFields,
         .items[].metadata.finalizers,
         .items[].metadata.annotations."kubectl.kubernetes.io/last-applied-configuration")' "$f"
     done
   ```

   For must-gather files, which contain one object each, use the same
   expression without the `.items[]` prefix.

   > **IMPORTANT:** Remove `ownerReferences` in particular. A restored object
   > with an owner reference to a deleted object is deleted by the garbage
   > collector.

3. Record the installed operators. The Subscriptions, not the CRs, decide which
   components you enable later, because some operators have no CRs:

   ```terminal
   $ oc get subscriptions.operators.coreos.com -A \
       -o jsonpath='{range .items[*]}{.spec.name}{"\t"}{.metadata.namespace}{"\t"}{.metadata.name}{"\n"}{end}' \
       | grep -E '^(node-healthcheck-operator|self-node-remediation|storage-based-remediation|fence-agents-remediation|machine-deletion-remediation|node-maintenance-operator)\b' > medik8s-backup/installed-operators.txt
   ```

4. If the operators ran in a namespace other than
   `openshift-workload-availability`, back up the Secrets that your
   configuration refers to, such as FAR credential Secrets. The must-gather
   output does not contain Secret values.

### Result

- The `medik8s-backup` directory contains the CRs without runtime fields, and
  `installed-operators.txt`.

<!-- module: procedure -->
## Remove the separate operators

Remove the separate operators in a safe order. Wait for each step to finish
before you start the next. Deleting the CRs while the operators still run lets
the operators remove their own finalizers.

### Before you begin

- Complete [Back up the configuration](#back-up-the-configuration).
- The health checks are paused, as described in
  [Prepare the cluster](#prepare-the-cluster).
- Run the remediation and node maintenance check from
  [Prepare the cluster](#prepare-the-cluster) again. Continue only if it
  returns no resources.

### Procedure

1. Delete every CR of the six API groups. Run the remediation and node
   maintenance check again immediately before the deletion, so that no request
   is deleted while it is in progress. The following command checks first and
   deletes only if no request exists:

   ```terminal
   $ requests=""
   $ if ! crds=$(oc get crd -o name); then
       echo "Cannot list CRDs. Not deleting anything."
     else
       kinds=$(printf '%s\n' "$crds" \
         | grep -E '/(selfnoderemediations|fenceagentsremediations|machinedeletionremediations|storagebasedremediations|nodemaintenances)\.' \
         | cut -d/ -f2 | paste -sd, -)
       if [ -n "$kinds" ] && ! requests=$(oc get "$kinds" -A -o name); then
         echo "The request check failed. Not deleting anything."
       elif [ -n "$requests" ]; then
         echo "Requests in progress, wait and run this step again:"; echo "$requests"
       else
         for g in remediation.medik8s.io self-node-remediation.medik8s.io \
                  storage-based-remediation.medik8s.io fence-agents-remediation.medik8s.io \
                  machine-deletion-remediation.medik8s.io nodemaintenance.medik8s.io; do
           for crd in $(oc get crd -o jsonpath="{range .items[?(@.spec.group=='$g')]}{.metadata.name}{' '}{end}"); do
             case "$crd" in
               selfnoderemediations.*|fenceagentsremediations.*|\
               machinedeletionremediations.*|storagebasedremediations.*|\
               nodemaintenances.*)
                 continue
                 ;;
             esac
             oc delete "$crd" --all -A || {
               echo "Deleting $crd failed. Stopped; fix the error and run this step again."
               break 2
             }
           done
         done
       fi
     fi
   ```

   The command deletes nothing if it cannot list the CRDs or the requests, and
   it stops at the first deletion that fails. For example, the Node Health Check
   webhook rejects deleting a `NodeHealthCheck` whose status shows a
   remediation; stopping there keeps the remediation requests in place.

   The command never deletes remediation or node maintenance requests. Because
   the health checks are paused, no new remediation request is created between
   the check and the deletion. Do not create `NodeMaintenance` resources during
   the upgrade.

   <!-- TODO(#88): align medik8s/.github#77 and the medik8s-cli scripts with the
        pause, re-check and resume steps, and with skipping requests here. -->

   Then confirm that none remain by running the record command from
   [Prepare the cluster](#prepare-the-cluster). If the output lists a request,
   it was created after the check. Do not continue until it is finished and
   removed. For a `NodeMaintenance`, delete it while NMO still runs, so that NMO
   returns the node to service.

   Deleting the `SelfNodeRemediationConfig` stops the SNR node agents. Deleting
   the `StorageBasedRemediationConfig` stops the SBR node agents.

2. Wait for the workloads that the operators created from those CRs, such as the
   `self-node-remediation-ds` daemon set, to be removed by garbage collection:

   ```terminal
   $ if ds=$(oc get daemonset -A -o name); then
       grep -E 'self-node-remediation|sbr-agent' <<< "$ds" || echo "No agent daemon set remains."
     else
       echo "Cannot list daemon sets. Run this check again."
     fi
   ```

   Wait until the command prints `No agent daemon set remains`.

3. Remove each operator's `Subscription` and `ClusterServiceVersion` (CSV):

   ```terminal
   $ oc delete subscriptions.operators.coreos.com <subscription_name> -n <namespace>
   $ oc delete csv <installed_csv_name> -n <namespace>
   ```

   Wait until the CSVs no longer exist.

   Do not delete the CRDs, `OperatorGroup` resources or namespaces.

4. Confirm that deleting the CSVs left the CRDs in place. Check that no shared
   CRD has an owner reference to a CSV:

   ```terminal
   $ if crds=$(oc get crd -o json) &&
        owned=$(jq -r '.items[] | select(.spec.group | endswith("medik8s.io"))
          | select(any(.metadata.ownerReferences[]?; .kind == "ClusterServiceVersion"))
          | .metadata.name' <<< "$crds"); then
       if [ -n "$owned" ]; then
         printf '%s\n' "$owned"
       else
         echo "No shared CRD has a CSV owner reference."
       fi
     else
       echo "Cannot check the CRD owner references. Stop and rerun this check."
     fi
   ```

   If the command lists CRDs, a CSV still owns them. Remove the owner reference
   from each listed CRD:

   ```terminal
   $ oc patch crd <crd_name> --type=json -p '[{"op":"remove","path":"/metadata/ownerReferences"}]'
   ```

5. Confirm that no CSV still claims the shared CRDs:

   ```terminal
   $ if csvs=$(oc get csv -A -o json) &&
        owners=$(jq -r '
          .items[] | select(.status.reason != "Copied")
          | .metadata.namespace as $ns | .metadata.name as $csv
          | (.spec.customresourcedefinitions.owned // [])[]
          | select(.name | endswith(".medik8s.io"))
          | "\($ns)/\($csv) owns \(.name)"
        ' <<< "$csvs"); then
       if [ -n "$owners" ]; then
         printf '%s\n' "$owners"
       else
         echo "No CSV owns the shared CRDs."
       fi
     else
       echo "Cannot verify CRD ownership. Stop and rerun this check." >&2
     fi
   ```

   Continue only if the command prints `No CSV owns the shared CRDs`.

6. Record the versions stored for each CRD. WAO must still serve every one of
   them:

   ```terminal
   $ oc get crd selfnoderemediations.self-node-remediation.medik8s.io \
       -o jsonpath='{.status.storedVersions}{"\n"}'
   ```

### Result

- No separate operator `Subscription` or CSV remains.
- The medik8s CRDs still exist, and no CSV owns them.

Some objects of the separate operators remain, because OLM does not delete them:
cluster roles such as `*-ext-remediation` and `*-metrics-reader`, the
`sbr-operator-sbr-agent-rolebinding` cluster role binding and its service
account, the `node-remediation-console-plugin` console plugin, the
`node-healthcheck-operator-aggregation` cluster role and the `medik8s-leases`
namespace. Leave them in place. WAO uses the same objects and takes them over
when you install it.

<!-- module: procedure -->
## Install the Workload Availability Operator

Install WAO by following
[Installing the Workload Availability Operator](installing.md), with these
changes:

- Skip the prerequisite check for separate operators, because you have just
  removed them.
- If you use the CLI procedure, check whether the namespace and an
  OperatorGroup in it exist:

  ```terminal
  $ oc get namespace openshift-workload-availability
  $ oc get operatorgroup -n openshift-workload-availability
  ```

  - If the separate operators were installed in
    `openshift-workload-availability`, both exist. Skip the `Namespace` and
    `OperatorGroup` steps, and keep the existing OperatorGroup. A second
    OperatorGroup in the namespace blocks the installation.
  - If the namespace does not exist, run both steps.
  - If the namespace exists but the second command prints
    `No resources found`, skip the `Namespace` step and run the `OperatorGroup`
    step.
- Do not enable components yet.

After installation, check that every version recorded in step 6 of
[Remove the separate operators](#remove-the-separate-operators) is served:

```terminal
$ oc get crd selfnoderemediations.self-node-remediation.medik8s.io \
    -o jsonpath='{range .spec.versions[*]}{.name}{" served="}{.served}{" storage="}{.storage}{"\n"}{end}'
```

Every stored version, and the `apiVersion` of each backed-up CR, must appear
with `served=true`.

<!-- module: procedure -->
## Enable the components you used before

Enable a WAO component for each separate operator that was installed.

### Before you begin

- WAO is installed and its CSV shows `Succeeded`.

### Procedure

1. Read `medik8s-backup/installed-operators.txt` and find the WAO component key
   for each package in the mapping table.
2. Patch `WorkloadAvailabilityConfig/cluster`. WAO has already created this
   resource, so patch it rather than create it. For example, if NHC, SNR and
   NMO were installed:

   ```terminal
   $ oc patch workloadavailabilityconfig cluster --type merge \
       -p '{"spec":{"components":{"nodeHealthCheck":{"enabled":true},"selfNodeRemediation":{"enabled":true},"nodeMaintenance":{"enabled":true}}}}'
   ```

### Result

- Each enabled component shows phase `Available`:

  ```terminal
  $ oc get workloadavailabilityconfig cluster \
      -o jsonpath='{range .status.components[*]}{.name}{"\t"}{.phase}{"\n"}{end}'
  ```

When you enable SNR, it creates its default `self-node-remediation-config` and
`self-node-remediation-automatic-strategy-template` again, about 20 seconds after
the component becomes `Available`. Restoring your backed-up versions in the next
step updates them to your previous settings.

<!-- module: procedure -->
## Restore and verify the configuration

Restore the backed-up CRs and confirm that remediation works as before.

### Before you begin

- The components that you need are `Available`.
- If the namespace changed, the `NodeHealthCheck` files refer to template
  namespaces that exist, and the Secrets that the configuration needs exist in
  `openshift-workload-availability`.

### Procedure

1. If the separate operators ran in a namespace other than
   `openshift-workload-availability`, change the namespace of the backed-up
   namespaced CRs. Keep `openshift-machine-api` for the templates that machine
   health checks use. For files created with option 2, which contain a list, run
   the following command for each file:

   ```terminal
   $ yq -i '(.items[] | select(.metadata.namespace != null and .metadata.namespace != "openshift-machine-api")
       | .metadata.namespace) = "openshift-workload-availability"' medik8s-backup/<file>.yaml
   ```

   For must-gather files, which contain one object each, use:

   ```terminal
   $ yq -i 'with(select(.metadata.namespace != null and .metadata.namespace != "openshift-machine-api");
       .metadata.namespace = "openshift-workload-availability")' <file>.yaml
   ```

   `oc apply -n openshift-workload-availability` rejects an object whose
   `metadata.namespace` is different, so this step is required before the dry
   run.

2. Check each backed-up file against the installed CRDs without changing the
   cluster:

   ```terminal
   $ oc apply --dry-run=server -f medik8s-backup/<file>.yaml
   ```

   Skip files that contain no objects. For them, `oc apply` fails with
   `error: no objects passed to apply`.

   The dry run checks fields and admission rules. It does not check that the
   templates a `NodeHealthCheck` refers to exist.

3. Apply the template and configuration CRs first. Each object is restored to
   the namespace in its `metadata.namespace`:

   ```terminal
   $ oc apply -f medik8s-backup/<template_or_config>.yaml
   ```

   For objects that SNR has already created again, such as
   `self-node-remediation-config`, `oc apply` prints a warning that the
   `kubectl.kubernetes.io/last-applied-configuration` annotation is missing and
   reports `configured`. The warning is harmless.

4. Apply the `NodeHealthCheck` CRs last, so that their template references
   resolve:

   ```terminal
   $ oc apply -f medik8s-backup/nhc.yaml
   ```

   Do not restore `SelfNodeRemediation`, `FenceAgentsRemediation`,
   `MachineDeletionRemediation`, `StorageBasedRemediation` or `NodeMaintenance`
   requests. They describe work that was in progress and must not be created
   again.

   You took the backup after pausing, so the restored `NodeHealthCheck`
   resources keep the `upgrade-to-wao` pause request. WAO starts no
   remediation until you resume it in the next step.

5. Resume remediation. Remove the `upgrade-to-wao` pause request from each
   `NodeHealthCheck`, and keep any other pause requests:

   ```terminal
   $ if nhcs=$(oc get nodehealthcheck -o name); then
       while read -r nhc; do
         [ -n "$nhc" ] || continue
         pauses=$(oc get "$nhc" -o json \
           | jq -c '[(.spec.pauseRequests // [])[] | select(. != "upgrade-to-wao")]') &&
         oc patch "$nhc" --type merge -p "{\"spec\":{\"pauseRequests\":$pauses}}" || {
           echo "Resuming $nhc failed. Stop, fix the error and run this step again."
           break
         }
       done <<< "$nhcs"
     else
       echo "Cannot list NodeHealthCheck resources. Stop and run this step again."
     fi
   ```

   If NHC is not installed, `oc` reports that the resource type does not
   exist. Skip this command in that case.

   Then remove the pause annotation from the machine health checks that you
   paused. The command changes only machine health checks marked
   `upgrade-to-wao`:

   ```terminal
   $ if mhcs=$(oc get machinehealthchecks.machine.openshift.io -A -o json) &&
        targets=$(jq -r '.items[]
          | select(.metadata.annotations["cluster.x-k8s.io/paused"] == "upgrade-to-wao")
          | "\(.metadata.namespace) \(.metadata.name)"' <<< "$mhcs"); then
       [ -n "$targets" ] || echo "No machine health check to resume."
       while read -r ns name; do
         [ -n "$name" ] || continue
         oc annotate machinehealthchecks.machine.openshift.io "$name" -n "$ns" \
           cluster.x-k8s.io/paused- || {
           echo "Resuming $ns/$name failed. Stop, fix the error and run this step again."
           break
         }
       done <<< "$targets"
     else
       echo "Cannot list machine health checks. Stop and run this step again."
     fi
   ```

   Confirm that no `NodeHealthCheck` shows phase `Paused`, unless it had a pause
   request before the upgrade:

   ```terminal
   $ oc get nodehealthcheck \
       -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,PAUSE:.spec.pauseRequests
   ```

### Result

1. Check WAO and the restored CRs:

   ```terminal
   $ oc get workloadavailabilityconfig cluster -o yaml
   $ oc get pods -n openshift-workload-availability
   ```

   Confirm that:

   - The WAO CSV is `Succeeded`.
   - The enabled components match the recorded operators.
   - Each CR you restored exists.
   - No separate operator `Subscription` or CSV remains.

2. Repeat the remediation test from [Prepare the cluster](#prepare-the-cluster)
   and confirm that the node is remediated as before.

Keep the backup until you have verified WAO.

<!-- module: procedure -->
## Roll back to the separate operators

You can return to the separate operators by reversing the procedure.

- **Before WAO reconciles the restored CRs**, you can roll back predictably:
  remove WAO, reinstall the separate operators from the recorded Subscriptions,
  and restore the CRs from the backup to their original namespaces.
- **After WAO has reconciled the restored CRs or created remediation
  resources**, rollback is no longer predictable and needs a manual review.

The backup was taken after pausing. After a rollback, resume remediation with
the commands in step 5 of
[Restore and verify the configuration](#restore-and-verify-the-configuration).
If you stop the upgrade before you remove the separate operators, run the same
commands to resume remediation.

<!-- TODO(D4): state the supported rollback window and add the step-by-step
     procedure, based on medik8s-cli scripts/poc/rollback-to-medik8s.sh:
     1. While WAO runs, delete the component CRs so that finalizers clear.
     2. Delete WorkloadAvailabilityConfig/cluster, then the WAO Subscription and CSV.
     3. Reinstall the operators from the captured Subscriptions.
     4. Restore the CRs to their original namespaces. -->

## Related information

- [Installing the Workload Availability Operator](installing.md)
- [Uninstalling the Workload Availability Operator](uninstalling.md)
- [Troubleshooting: installation and upgrade](troubleshooting.md#installation-and-upgrade)
- [medik8s must-gather](https://github.com/medik8s/must-gather)
