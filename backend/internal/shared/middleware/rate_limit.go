package middleware

import (
	"math"
	"net"
	"net/http"
	"strconv"
	"sync"
	"time"

	"alice-backend/internal/shared/response"

	"github.com/gin-gonic/gin"
)

// RateLimit membatasi jumlah permintaan per alamat IP dalam satu jendela
// waktu (fixed window). Dipakai untuk memperlambat tebakan password
// beruntun (brute force) pada endpoint autentikasi.
//
// Padanan Laravel: middleware `throttle:{maxRequests},{minutes}`.
//
// Catatan: penyimpanan hitungan ada di memori proses, jadi cukup untuk
// satu server. Kalau nanti backend dijalankan lebih dari satu instance,
// hitungan perlu dipindah ke penyimpanan bersama (misalnya Redis).
//
// Kunci pembatas diambil dari alamat IP koneksi (RemoteAddr), BUKAN dari
// header X-Forwarded-For, supaya klien tidak bisa memalsukan IP untuk
// lolos dari batas. Kalau backend dipasang di belakang reverse proxy,
// sesuaikan cara mengambil IP klien di sini.
func RateLimit(maxRequests int, per time.Duration) gin.HandlerFunc {
	if maxRequests <= 0 {
		maxRequests = 1
	}
	if per <= 0 {
		per = time.Minute
	}

	type bucket struct {
		count   int
		resetAt time.Time
	}

	var (
		mu      sync.Mutex
		buckets = make(map[string]*bucket)
	)

	// cleanup membuang catatan IP yang jendelanya sudah lewat supaya map
	// tidak tumbuh terus. Dipanggil sesekali saat jumlah entri membesar.
	cleanup := func(now time.Time) {
		if len(buckets) < 1000 {
			return
		}
		for key, b := range buckets {
			if !now.Before(b.resetAt) {
				delete(buckets, key)
			}
		}
	}

	return func(c *gin.Context) {
		ip := clientIP(c.Request)
		now := time.Now()

		mu.Lock()
		cleanup(now)
		b, ok := buckets[ip]
		if !ok || !now.Before(b.resetAt) {
			b = &bucket{resetAt: now.Add(per)}
			buckets[ip] = b
		}
		b.count++
		count := b.count
		retryAfter := b.resetAt.Sub(now)
		mu.Unlock()

		if count > maxRequests {
			seconds := int(math.Ceil(retryAfter.Seconds()))
			if seconds < 1 {
				seconds = 1
			}
			c.Header("Retry-After", strconv.Itoa(seconds))
			c.AbortWithStatusJSON(http.StatusTooManyRequests,
				response.Fail("Terlalu banyak permintaan. Silakan coba lagi dalam beberapa saat."))
			return
		}

		c.Next()
	}
}

// clientIP mengambil alamat IP tanpa port dari RemoteAddr.
func clientIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}
