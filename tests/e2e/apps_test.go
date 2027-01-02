package e2e

import (
	"io"
	"net/http"
	"time"

	. "github.com/onsi/ginkgo/v2"
	. "github.com/onsi/gomega"
	corev1 "k8s.io/api/core/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/utils/ptr"
	gatewayclient "sigs.k8s.io/gateway-api/pkg/client/clientset/versioned"
)

var _ = Describe("Apps", Label("apps"), func() {
	It("rejects privilege escalation under Restricted pod security", func(ctx SpecContext) {
		pods := lab.Client.CoreV1().Pods(testNamespace)
		candidate := &corev1.Pod{
			ObjectMeta: metav1.ObjectMeta{GenerateName: "test-admission-"},
			Spec:       fixturePod(ctx, "control").Spec,
		}
		options := metav1.CreateOptions{DryRun: []string{metav1.DryRunAll}}
		_, err := pods.Create(ctx, candidate, options)
		Expect(err).NotTo(HaveOccurred())

		security := candidate.Spec.Containers[0].SecurityContext
		Expect(security).NotTo(BeNil())
		security.AllowPrivilegeEscalation = ptr.To(true)
		_, err = pods.Create(ctx, candidate, options)
		Expect(apierrors.IsForbidden(err)).To(BeTrue(), "expected admission denial, got %v", err)
		Expect(err).To(MatchError(ContainSubstring(`violates PodSecurity "restricted`)))
	}, SpecTimeout(5*time.Minute))

	It("serves the test application over HTTPS", func(ctx SpecContext) {
		client, err := gatewayclient.NewForConfig(lab.RESTConfig())
		Expect(err).NotTo(HaveOccurred())
		route, err := client.GatewayV1().HTTPRoutes(testNamespace).Get(ctx, "test-echo", metav1.GetOptions{})
		Expect(err).NotTo(HaveOccurred())
		Expect(route.Spec.Hostnames).To(HaveLen(1))

		transport := &http.Transport{Proxy: nil}
		DeferCleanup(transport.CloseIdleConnections)
		https := &http.Client{
			Transport:     transport,
			Timeout:       10 * time.Second,
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		}
		Eventually(func(g Gomega) {
			request, err := http.NewRequestWithContext(
				ctx,
				http.MethodGet,
				"https://"+string(route.Spec.Hostnames[0]),
				nil,
			)
			g.Expect(err).NotTo(HaveOccurred())
			response, err := https.Do(request)
			g.Expect(err).NotTo(HaveOccurred())
			body, err := io.ReadAll(io.LimitReader(response.Body, 1024))
			closeErr := response.Body.Close()
			g.Expect(err).NotTo(HaveOccurred())
			g.Expect(closeErr).NotTo(HaveOccurred())
			g.Expect(response.StatusCode).To(Equal(http.StatusOK))
			g.Expect(string(body)).To(Equal("homelab-e2e"))
		}).
			WithContext(ctx).
			WithTimeout(3 * time.Minute).
			WithPolling(5 * time.Second).
			Should(Succeed())
	}, SpecTimeout(5*time.Minute))
})
