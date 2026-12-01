# NodeHealthCheck admission

WAO validates `NodeHealthCheck` policies even before the NHC controller starts. When an escalation chain repeats a template kind, the webhook lists all template objects of that kind across the cluster. Every object in the list must carry the `remediation.medik8s.io/multiple-templates-support` annotation. A single reference to a kind does not require this list.

## Permissions for a custom remediation provider

Install the provider's ClusterRole with the label `rbac.ext-remediation/aggregate-to-ext-remediation: "true"`. Include the verb `list` on the API group and plural resource name of the template. This example grants access to templates in `remediation.example.com`.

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

The provider supplies the additional permissions that NHC needs to manage remediation requests. Kubernetes adds the complete rules of each labeled role to the NHC and WAO aggregate roles. Review those rules when installing a provider. They can include writes to remediation requests. The webhook itself uses only `list` to validate repeated kinds. [NHC provider guide](https://github.com/medik8s/node-healthcheck-operator/blob/main/docs/configuration.md#rbac-and-role-aggregation)

WAO installs its own aggregate role, `workload-availability-operator-remediation-providers`. WAO sets the subject of the accompanying binding to its manager service account in the installation namespace. Kubernetes updates the aggregate role when provider roles change. Allow time for those updates before submitting a policy.

## Diagnose a rejection

Older WAO bundles grant the webhook static access to the four bundled template kinds. On these versions, a custom provider can correctly grant access to NHC while WAO lacks permission to list the templates. The user sees `duplicate template kind`. The validator also returns that error for an empty list or a template missing the annotation.

A cluster administrator can check the webhook's permission. Set `wao_namespace` to the installation namespace.

```sh
wao_account=$(oc -n "$wao_namespace" get deployment workload-availability-operator-controller-manager \
  -o jsonpath='{.spec.template.spec.serviceAccountName}')
oc auth can-i list exampleremediationtemplates.remediation.example.com --all-namespaces \
  --as="system:serviceaccount:${wao_namespace}:${wao_account}"
```

On an older version, the least-privilege workaround is a dedicated ClusterRole with `verbs: ["list"]` on the exact template resource. Use a ClusterRoleBinding to grant that role to the service account from the WAO deployment. Specify its installation namespace in the binding subject. If the permission check succeeds, check the annotation on every template object of that kind.
