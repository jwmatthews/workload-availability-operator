package controller

import (
	"context"
	"fmt"
	"slices"

	rbacv1 "k8s.io/api/rbac/v1"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/reconcile"
)

const providerBindingName = "workload-availability-operator-remediation-providers"

// OLM installs the empty binding. The manager sets its subject from the pod's namespace and service account.
// The cache restricts list and watch requests to metadata.name so RBAC can use resourceNames.
// +kubebuilder:rbac:groups=rbac.authorization.k8s.io,resources=clusterrolebindings,resourceNames=workload-availability-operator-remediation-providers,verbs=get;list;watch;patch
// +kubebuilder:rbac:groups=rbac.authorization.k8s.io,resources=clusterroles,resourceNames=workload-availability-operator-remediation-providers,verbs=bind

// SetupProviderBinding reconciles the binding independently of the NHC operand and the config CR.
func SetupProviderBinding(mgr ctrl.Manager, namespace, serviceAccountName string) error {
	c := mgr.GetClient()
	return ctrl.NewControllerManagedBy(mgr).
		Named("remediation-provider-binding").
		For(&rbacv1.ClusterRoleBinding{}).
		Complete(reconcile.Func(func(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
			binding := &rbacv1.ClusterRoleBinding{}
			if err := c.Get(ctx, req.NamespacedName, binding); err != nil {
				return ctrl.Result{}, client.IgnoreNotFound(err)
			}
			wantRole := rbacv1.RoleRef{APIGroup: rbacv1.GroupName, Kind: "ClusterRole", Name: providerBindingName}
			if binding.Name != providerBindingName || binding.RoleRef != wantRole ||
				binding.Labels["app.kubernetes.io/name"] != "workload-availability-operator" {
				return ctrl.Result{}, reconcile.TerminalError(fmt.Errorf("conflicting ClusterRoleBinding %q: check its roleRef and ownership label", binding.Name))
			}
			subjects := []rbacv1.Subject{{
				Kind: rbacv1.ServiceAccountKind, Name: serviceAccountName, Namespace: namespace,
			}}
			if slices.Equal(binding.Subjects, subjects) {
				return ctrl.Result{}, nil
			}
			patch := client.MergeFromWithOptions(binding.DeepCopy(), client.MergeFromWithOptimisticLock{})
			binding.Subjects = subjects
			return ctrl.Result{}, c.Patch(ctx, binding, patch)
		}))
}
