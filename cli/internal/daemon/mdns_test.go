package daemon

import (
	"context"
	"errors"
	"net"
	"net/http"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

type fakeMDNSHandle struct {
	shutdowns atomic.Int32
}

func (h *fakeMDNSHandle) Shutdown() {
	h.shutdowns.Add(1)
}

type fakeMDNSRecord struct {
	reg    mdnsRegistration
	handle *fakeMDNSHandle
}

type fakeMDNSAdvertiser struct {
	mu      sync.Mutex
	records []fakeMDNSRecord
	err     error
	notify  chan struct{}
}

func newFakeMDNSAdvertiser() *fakeMDNSAdvertiser {
	return &fakeMDNSAdvertiser{
		notify: make(chan struct{}, 16),
	}
}

func (f *fakeMDNSAdvertiser) Register(reg mdnsRegistration) (mdnsHandle, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.err != nil {
		return nil, f.err
	}
	h := &fakeMDNSHandle{}
	f.records = append(f.records, fakeMDNSRecord{reg: reg, handle: h})
	select {
	case f.notify <- struct{}{}:
	default:
	}
	return h, nil
}

func (f *fakeMDNSAdvertiser) count() int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return len(f.records)
}

func (f *fakeMDNSAdvertiser) snapshot() []fakeMDNSRecord {
	f.mu.Lock()
	defer f.mu.Unlock()
	out := make([]fakeMDNSRecord, len(f.records))
	copy(out, f.records)
	return out
}

func waitForCount(t *testing.T, adv *fakeMDNSAdvertiser, want int) {
	t.Helper()
	deadline := time.After(2 * time.Second)
	for {
		if adv.count() >= want {
			return
		}
		select {
		case <-adv.notify:
		case <-deadline:
			t.Fatalf("timed out waiting for %d mDNS registrations, got %d", want, adv.count())
		}
	}
}

func TestMDNSInstanceName(t *testing.T) {
	if got := mdnsInstanceName("MacBook Pro", "abcdef123456"); got != "MacBook Pro-abcdef" {
		t.Fatalf("unexpected instance name: %q", got)
	}
	if got := mdnsInstanceName("   ", "xyz98765"); got != "airclipboard-xyz987" {
		t.Fatalf("unexpected fallback instance name: %q", got)
	}
	longName := strings.Repeat("a", 80)
	got := mdnsInstanceName(longName, "12345678")
	if len(got) > 63 {
		t.Fatalf("instance name exceeded 63 bytes: len=%d (%q)", len(got), got)
	}
	if !strings.HasSuffix(got, "-123456") {
		t.Fatalf("expected sender suffix preserved, got %q", got)
	}
}

func TestResolveMDNSNetworkLoopbackSkipped(t *testing.T) {
	for _, raw := range []string{"127.0.0.1:47890", "[::1]:47890"} {
		addr, err := net.ResolveTCPAddr("tcp", raw)
		if err != nil {
			t.Fatalf("ResolveTCPAddr(%q): %v", raw, err)
		}
		_, _, skip := resolveMDNSNetwork(addr)
		if !skip {
			t.Fatalf("expected loopback %q to skip mDNS", raw)
		}
	}
}

func TestMDNSLifecycleUnpairedToPairedToListenChangeToExit(t *testing.T) {
	adv := newFakeMDNSAdvertiser()
	d, err := New(nil, clipboard.NewMemoryProvider(""), "")
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	d.mdnsAdv = adv
	d.mdnsNetResolver = func(boundAddr net.Addr) ([]net.Interface, []string, bool) {
		return nil, []string{"192.168.1.42"}, false
	}

	ctx, cancel := context.WithCancel(context.Background())
	runDone := make(chan error, 1)
	go func() { runDone <- d.Run(ctx) }()

	// Wait briefly to confirm unpaired daemon does not advertise.
	time.Sleep(50 * time.Millisecond)
	if adv.count() != 0 {
		t.Fatalf("unpaired daemon should not advertise, got %d registrations", adv.count())
	}

	// Pair via Init on an ephemeral wildcard port.
	st, err := d.Init(InitRequest{
		RelayURL:   "http://127.0.0.1:1",
		DeviceName: "TestMac",
		ListenAddr: ":0",
	})
	if err != nil {
		t.Fatalf("Init: %v", err)
	}
	waitForCount(t, adv, 1)

	cfg, _, _, _ := d.currentConfig()
	recs := adv.snapshot()
	r1 := recs[0].reg
	if r1.Service != "_airclipboard._tcp" || r1.Domain != "local." {
		t.Fatalf("unexpected service/domain: %+v", r1)
	}
	_, portStr, _ := net.SplitHostPort(st.DirectAddr)
	if r1.Port <= 0 || portStr == "" {
		t.Fatalf("expected bound port, got port=%d directAddr=%q", r1.Port, st.DirectAddr)
	}
	if !slices.Contains(r1.TXT, "v=1") || !slices.Contains(r1.TXT, "sender_id="+cfg.SenderID) {
		t.Fatalf("unexpected TXT records: %v", r1.TXT)
	}
	wantInstance := mdnsInstanceName("TestMac", cfg.SenderID)
	if r1.Instance != wantInstance {
		t.Fatalf("instance=%q, want %q", r1.Instance, wantInstance)
	}

	// Change listen_addr via Pair -> old handle shut down, new one registered.
	uri, err := d.PairingURI()
	if err != nil {
		t.Fatalf("PairingURI: %v", err)
	}
	if _, err := d.Pair(PairRequest{URI: uri, DeviceName: "TestMac", ListenAddr: ":0"}); err != nil {
		t.Fatalf("Pair: %v", err)
	}
	waitForCount(t, adv, 2)
	recs = adv.snapshot()
	if recs[0].handle.shutdowns.Load() != 1 {
		t.Fatalf("expected first mDNS handle to be shut down on listen_addr change, got %d", recs[0].handle.shutdowns.Load())
	}
	if recs[1].handle.shutdowns.Load() != 0 {
		t.Fatalf("expected second mDNS handle to remain active")
	}

	// Exit daemon -> active handle shut down before Run returns.
	cancel()
	if err := <-runDone; err != nil {
		t.Fatalf("Run: %v", err)
	}
	if recs[1].handle.shutdowns.Load() != 1 {
		t.Fatalf("expected active mDNS handle to shut down on exit, got %d", recs[1].handle.shutdowns.Load())
	}
}

func TestMDNSNetworkChangeReregisters(t *testing.T) {
	adv := newFakeMDNSAdvertiser()
	secret, _ := crypto.GenerateMasterSecret()
	cfg := &config.Config{
		MasterSecret: secret,
		DeviceName:   "Laptop",
		SenderID:     "sender123456",
		ListenAddr:   ":0",
	}
	d, err := New(cfg, clipboard.NewMemoryProvider(""), "")
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	d.mdnsAdv = adv
	d.mdnsRefresh = 15 * time.Millisecond

	var mu sync.Mutex
	currentIPs := []string{"192.168.1.10"}
	d.mdnsNetResolver = func(boundAddr net.Addr) ([]net.Interface, []string, bool) {
		mu.Lock()
		defer mu.Unlock()
		out := make([]string, len(currentIPs))
		copy(out, currentIPs)
		return nil, out, false
	}

	ctx, cancel := context.WithCancel(context.Background())
	runDone := make(chan error, 1)
	go func() { runDone <- d.Run(ctx) }()

	waitForCount(t, adv, 1)

	mu.Lock()
	currentIPs = []string{"192.168.1.25"}
	mu.Unlock()

	waitForCount(t, adv, 2)
	recs := adv.snapshot()
	if recs[0].handle.shutdowns.Load() != 1 {
		t.Fatalf("expected old handle shut down after IP change")
	}
	if !slices.Equal(recs[1].reg.IPs, []string{"192.168.1.25"}) {
		t.Fatalf("expected updated IP in new registration, got %v", recs[1].reg.IPs)
	}

	cancel()
	<-runDone
	if recs[1].handle.shutdowns.Load() != 1 {
		t.Fatalf("expected new handle shut down on exit")
	}
}

func TestMDNSDisabledByEnv(t *testing.T) {
	t.Setenv(mdnsDisableEnv, "1")
	adv := newFakeMDNSAdvertiser()
	secret, _ := crypto.GenerateMasterSecret()
	cfg := &config.Config{
		MasterSecret: secret,
		DeviceName:   "Laptop",
		SenderID:     "sender123456",
		ListenAddr:   ":0",
	}
	d, err := New(cfg, clipboard.NewMemoryProvider(""), "")
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	d.mdnsAdv = adv
	d.mdnsNetResolver = func(boundAddr net.Addr) ([]net.Interface, []string, bool) {
		return nil, []string{"192.168.1.10"}, false
	}

	ctx, cancel := context.WithCancel(context.Background())
	runDone := make(chan error, 1)
	go func() { runDone <- d.Run(ctx) }()

	time.Sleep(50 * time.Millisecond)
	if adv.count() != 0 {
		t.Fatalf("expected 0 registrations when %s=1, got %d", mdnsDisableEnv, adv.count())
	}
	cancel()
	<-runDone
}

func TestMDNSRegisterFailureIsNonFatal(t *testing.T) {
	adv := newFakeMDNSAdvertiser()
	adv.err = errors.New("multicast unavailable")

	secret, _ := crypto.GenerateMasterSecret()
	cfg := &config.Config{
		MasterSecret: secret,
		DeviceName:   "Laptop",
		SenderID:     "sender123456",
		ListenAddr:   "127.0.0.1:0",
	}
	d, err := New(cfg, clipboard.NewMemoryProvider(""), "")
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	d.mdnsAdv = adv
	d.mdnsNetResolver = func(boundAddr net.Addr) ([]net.Interface, []string, bool) {
		return nil, []string{"192.168.1.10"}, false
	}

	ctx, cancel := context.WithCancel(context.Background())
	runDone := make(chan error, 1)
	go func() { runDone <- d.Run(ctx) }()

	// Direct Endpoint should still respond to /healthz even when mDNS fails.
	deadline := time.Now().Add(2 * time.Second)
	for d.DirectAddr() == "" && time.Now().Before(deadline) {
		time.Sleep(10 * time.Millisecond)
	}
	resp, err := http.Get("http://" + d.DirectAddr() + "/healthz")
	if err != nil {
		t.Fatalf("GET /healthz failed despite non-fatal mDNS error: %v", err)
	}
	_ = resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("expected 200 OK, got %d", resp.StatusCode)
	}

	cancel()
	<-runDone
}
