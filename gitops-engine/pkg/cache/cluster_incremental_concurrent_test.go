package cache

import (
	"fmt"
	"sync"
	"testing"

	"github.com/stretchr/testify/require"
	"k8s.io/client-go/rest"
)

// TestAddNamespaceConcurrent runs concurrent AddNamespace calls under -race to
// guard against unsynchronized writes to the shared apiMeta.namespaceCancels map.
func TestAddNamespaceConcurrent(t *testing.T) {
	existingPod := createPod("existing-pod", "existing-namespace")
	_, mockKubectl := setupFakeCluster(existingPod)
	cache := NewClusterCache(
		&rest.Config{},
		SetKubectl(mockKubectl),
		SetNamespaces([]string{"existing-namespace"}),
		WithIncrementalNamespaceSync(true),
	)
	require.NoError(t, cache.EnsureSynced())

	const goroutines = 16
	var wg sync.WaitGroup
	for i := 0; i < goroutines; i++ {
		wg.Add(1)
		ns := fmt.Sprintf("ns-%d", i)
		go func() { defer wg.Done(); _ = cache.AddNamespace(ns) }()
	}
	wg.Wait()
}

// TestAddRemoveNamespaceConcurrent runs concurrent adds and removes under -race.
func TestAddRemoveNamespaceConcurrent(t *testing.T) {
	existingPod := createPod("existing-pod", "existing-namespace")
	_, mockKubectl := setupFakeCluster(existingPod)
	cache := NewClusterCache(
		&rest.Config{},
		SetKubectl(mockKubectl),
		SetNamespaces([]string{"existing-namespace"}),
		WithIncrementalNamespaceSync(true),
	)
	require.NoError(t, cache.EnsureSynced())

	const goroutines = 16
	var wg sync.WaitGroup
	for i := 0; i < goroutines; i++ {
		wg.Add(2)
		ns := fmt.Sprintf("ns-%d", i)
		go func() { defer wg.Done(); _ = cache.AddNamespace(ns) }()
		go func() { defer wg.Done(); _ = cache.RemoveNamespace(ns) }()
	}
	wg.Wait()
}
