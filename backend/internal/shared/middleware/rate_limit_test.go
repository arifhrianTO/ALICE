package middleware

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/gin-gonic/gin"
)

func init() {
	gin.SetMode(gin.TestMode)
}

func TestRateLimitRejectsAfterThreshold(t *testing.T) {
	r := gin.New()
	r.GET("/uji", RateLimit(3, time.Minute), func(c *gin.Context) {
		c.Status(http.StatusOK)
	})

	for i := 1; i <= 3; i++ {
		w := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/uji", nil)
		req.RemoteAddr = "10.0.0.1:12345"
		r.ServeHTTP(w, req)
		if w.Code != http.StatusOK {
			t.Fatalf("permintaan ke-%d: status = %d, mau 200", i, w.Code)
		}
	}

	w := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/uji", nil)
	req.RemoteAddr = "10.0.0.1:54321"
	r.ServeHTTP(w, req)
	if w.Code != http.StatusTooManyRequests {
		t.Fatalf("permintaan ke-4: status = %d, mau 429", w.Code)
	}
	if w.Header().Get("Retry-After") == "" {
		t.Fatal("header Retry-After seharusnya ada pada balasan 429")
	}

	// IP berbeda punya hitungan sendiri.
	w = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodGet, "/uji", nil)
	req.RemoteAddr = "10.0.0.2:12345"
	r.ServeHTTP(w, req)
	if w.Code != http.StatusOK {
		t.Fatalf("IP lain: status = %d, mau 200", w.Code)
	}
}

func TestRateLimitResetsAfterWindow(t *testing.T) {
	r := gin.New()
	r.GET("/uji", RateLimit(1, 30*time.Millisecond), func(c *gin.Context) {
		c.Status(http.StatusOK)
	})

	kirim := func() int {
		w := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/uji", nil)
		req.RemoteAddr = "10.0.0.1:12345"
		r.ServeHTTP(w, req)
		return w.Code
	}

	if code := kirim(); code != http.StatusOK {
		t.Fatalf("permintaan pertama: status = %d, mau 200", code)
	}
	if code := kirim(); code != http.StatusTooManyRequests {
		t.Fatalf("permintaan kedua: status = %d, mau 429", code)
	}
	time.Sleep(40 * time.Millisecond)
	if code := kirim(); code != http.StatusOK {
		t.Fatalf("setelah jendela lewat: status = %d, mau 200", code)
	}
}
