package cache

import (
	"fmt"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	authorizationv1 "k8s.io/api/authorization/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/client-go/dynamic/fake"
	kubefake "k8s.io/client-go/kubernetes/fake"
	testcore "k8s.io/client-go/testing"

	"github.com/argoproj/argo-cd/gitops-engine/pkg/utils/kube/kubetest"
)

func rigSSAR(allowed bool) *kubefake.Clientset {
	k := kubefake.NewSimpleClientset()
	k.PrependReactor("create", "selfsubjectaccessreviews", func(a testcore.Action) (bool, runtime.Object, error) {
		sar := a.(testcore.CreateAction).GetObject().(*authorizationv1.SelfSubjectAccessReview)
		sar.Status.Allowed = allowed
		return true, sar, nil
	})
	return k
}

// FIX for finding 1: a transient error must not strand the GVK in apisMeta.
func TestRIG_TransientErrorDoesNotStrandGVK(t *testing.T) {
	pod := testPod1()
	cluster := newClusterWithOptions(t, []UpdateSettingsFunc{SetClientset(rigSSAR(false))}, pod)
	cluster.namespaces = []string{"default"}
	require.NoError(t, cluster.EnsureSynced())

	podGK := pod.GroupVersionKind().GroupKind()
	cluster.stopWatching(podGK, "default")

	failing, listed := true, 0
	fc := cluster.kubectl.(*kubetest.MockKubectlCmd).DynamicClient.(*fake.FakeDynamicClient)
	fc.PrependReactor("list", "*", func(a testcore.Action) (bool, runtime.Object, error) {
		if a.GetResource().Resource == "pods" && a.GetNamespace() == "default" {
			listed++
			if failing {
				return true, nil, apierrors.NewInternalError(fmt.Errorf("transient"))
			}
		}
		return false, nil, nil
	})
	err := runSynced(&cluster.lock, func() error { return cluster.startMissingWatches() })
	require.Error(t, err)
	assert.NotContains(t, cluster.apisMeta, podGK, "GVK must be dropped so it is retried")

	// Clear the fault: the GVK must now be picked up again.
	failing, listed = false, 0
	require.NoError(t, runSynced(&cluster.lock, func() error { return cluster.startMissingWatches() }))
	assert.Positive(t, listed, "pods must be re-listed once the fault clears")
	assert.Contains(t, cluster.apisMeta, podGK)
}

// FIX for finding 3: warnings are capped.
func TestRIG_SyncWarningsAreCapped(t *testing.T) {
	pod := testPod1()
	cluster := newClusterWithOptions(t, []UpdateSettingsFunc{SetClientset(rigSSAR(false))}, pod)
	nss := []string{}
	for i := 0; i < 47; i++ {
		nss = append(nss, fmt.Sprintf("ns%d", i))
	}
	cluster.namespaces = nss

	fc := cluster.kubectl.(*kubetest.MockKubectlCmd).DynamicClient.(*fake.FakeDynamicClient)
	fc.PrependReactor("list", "*", func(a testcore.Action) (bool, runtime.Object, error) {
		return true, nil, apierrors.NewForbidden(
			schema.GroupResource{Resource: a.GetResource().Resource}, "",
			fmt.Errorf(`User "system:serviceaccount:argocd:argocd-application-controller" cannot list resource %q in API group %q in the namespace %q`,
				a.GetResource().Resource, a.GetResource().Group, a.GetNamespace()))
	})
	require.NoError(t, cluster.EnsureSynced())

	w := cluster.GetClusterInfo().SyncWarnings
	joined := ""
	for i, s := range w {
		if i > 0 {
			joined += "; "
		}
		joined += s
	}
	t.Logf("47 namespaces x %d GVKs => %d warnings, %d bytes", len(cluster.apiResources), len(w), len(joined))
	assert.LessOrEqual(t, len(w), maxSyncWarnings+1)
	assert.Contains(t, joined, "and", "overflow marker present")
}
