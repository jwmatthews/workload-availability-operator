package controller

import (
	"context"

	. "github.com/onsi/ginkgo/v2"
	. "github.com/onsi/gomega"

	rbacv1 "k8s.io/api/rbac/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

const testManagerServiceAccount = "custom-wao-manager"

var _ = Describe("Remediation provider permissions", func() {
	It("binds the installed role to the local WAO account and repairs an empty binding after upgrade", func(ctx context.Context) {
		const name = "workload-availability-operator-remediation-providers"
		binding := &rbacv1.ClusterRoleBinding{
			ObjectMeta: metav1.ObjectMeta{Name: name, Labels: map[string]string{
				"app.kubernetes.io/name": "workload-availability-operator",
			}},
			RoleRef: rbacv1.RoleRef{APIGroup: rbacv1.GroupName, Kind: "ClusterRole", Name: name},
		}
		Expect(k8sClient.Create(ctx, binding)).To(Succeed())
		DeferCleanup(func(ctx context.Context) { Expect(k8sClient.Delete(ctx, binding)).To(Succeed()) })
		expectLocalAccount := func(g Gomega) {
			g.Expect(k8sClient.Get(ctx, client.ObjectKey{Name: name}, binding)).To(Succeed())
			g.Expect(binding.Subjects).To(Equal([]rbacv1.Subject{{
				Kind: "ServiceAccount", Namespace: ns, Name: testManagerServiceAccount,
			}}))
		}
		Eventually(expectLocalAccount).Should(Succeed())
		binding.Subjects = nil
		Expect(k8sClient.Update(ctx, binding)).To(Succeed())
		Eventually(expectLocalAccount).Should(Succeed())
	})
})
