package benchmarks

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/khuedoan/homelab/tests/internal/cluster"
	. "github.com/onsi/ginkgo/v2"
	. "github.com/onsi/gomega"
)

var _ = Describe("Security", Label("security"), func() {
	It("checks CIS controls for each K3s role", func(ctx SpecContext) {
		t := GinkgoTB()

		for _, node := range lab.Target.Names {
			By(node)
			auditNode(ctx, t, node)
		}
	}, SpecTimeout(30*time.Minute))
})

func auditNode(ctx context.Context, t testing.TB, node string) {
	t.Helper()

	namespace := cluster.Namespace(ctx, t, lab.Client)
	By("running CIS checks on " + node)
	expected := []string{"node"}
	if lab.Target.Hosts[node].Role == "server" {
		expected = []string{"master", "node", "etcd"}
	}
	spec := cluster.PodSpec(t, "testdata/kube-bench.yaml", map[string]string{
		"Node":    node,
		"Targets": strings.Join(expected, ","),
	})
	logs := cluster.RunJob(ctx, t, lab, namespace, "kube-bench", spec)
	var report struct {
		Controls []cisControl
	}
	diagnostics, err := decodeReport(logs, &report)
	if diagnostics != "" {
		t.Log(diagnostics)
	}
	Expect(err).NotTo(HaveOccurred(), "%s", logs)
	targets := make([]string, 0, len(report.Controls))
	for _, result := range report.Controls {
		targets = append(targets, result.Target)
		AddReportEntry("cis/"+node+"/"+result.Target, result)
		t.Logf(
			"%s %s CIS checks: %d pass, %d fail, %d manual warnings",
			node,
			result.Target,
			result.Pass,
			result.Fail,
			result.Warn,
		)
		Expect(result.Pass+result.Fail).To(BeNumerically(">", 0), "CIS checks must execute rather than only warn")
		Expect(result.Fail).To(BeZero(), "CIS failures on %s/%s:\n%s", node, result.Target, logs)
	}
	Expect(targets).To(ConsistOf(expected))
}

type cisControl struct {
	Target string `json:"node_type"`
	Pass   int    `json:"total_pass"`
	Fail   int    `json:"total_fail"`
	Warn   int    `json:"total_warn"`
}
